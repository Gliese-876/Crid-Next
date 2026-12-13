package cn.crid.next.platform

import android.Manifest
import android.content.ContentUris
import android.content.Context
import android.content.pm.PackageManager
import android.os.CancellationSignal
import android.provider.CalendarContract
import cn.crid.next.core.HolidayDay
import java.text.Normalizer
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneOffset
import java.time.temporal.ChronoUnit
import kotlinx.coroutines.CancellationException
import kotlin.coroutines.resume
import kotlinx.coroutines.suspendCancellableCoroutine

/** Only normalized holiday dates leave this reader. No calendar IDs, attendees, notes or titles are saved. */
internal object CalendarHolidays {
    fun authorized(context: Context): Boolean =
        context.checkSelfPermission(Manifest.permission.READ_CALENDAR) == PackageManager.PERMISSION_GRANTED

    suspend fun read(context: Context, year: Int): List<HolidayDay>? {
        if (!authorized(context)) return null
        val start = LocalDate.of(year, 1, 1)
        val uri = CalendarContract.Instances.CONTENT_URI.buildUpon()
        // Android encodes all-day events as UTC midnights, with an exclusive end.
        ContentUris.appendId(uri, start.atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli())
        ContentUris.appendId(uri, start.plusYears(1).atStartOfDay(ZoneOffset.UTC).toInstant().toEpochMilli())
        val fields = arrayOf(CalendarContract.Instances.BEGIN, CalendarContract.Instances.END,
            CalendarContract.Instances.TITLE, CalendarContract.Instances.CALENDAR_DISPLAY_NAME)
        val where =
            "${CalendarContract.Events.ALL_DAY}=1 AND ${CalendarContract.Calendars.VISIBLE}=1 AND " +
                "(${CalendarContract.Events.STATUS} IS NULL OR ${CalendarContract.Events.STATUS}!=${CalendarContract.Events.STATUS_CANCELED}) AND " +
                "(${CalendarContract.Events.SELF_ATTENDEE_STATUS} IS NULL OR " +
                "${CalendarContract.Events.SELF_ATTENDEE_STATUS}!=${CalendarContract.Attendees.ATTENDEE_STATUS_DECLINED})"
        return suspendCancellableCoroutine { continuation ->
            val signal = CancellationSignal()
            continuation.invokeOnCancellation { signal.cancel() }
            val result = try {
                val inference = HolidayInference(year)
                context.contentResolver.query(uri.build(), fields, where, null, null, signal)?.use { rows ->
                    var count = 0
                    while (rows.moveToNext()) {
                        if (!continuation.isActive || ++count > 10_000) return@use null
                        fun dateAt(column: Int) = Instant.ofEpochMilli(rows.getLong(column)).atZone(ZoneOffset.UTC).toLocalDate()
                        inference.add(rows.getString(2) ?: continue, dateAt(0), dateAt(1), rows.getString(3).orEmpty())
                    }
                    inference.days()
                }
            } catch (cancelled: CancellationException) {
                throw cancelled
            } catch (_: RuntimeException) {
                // Some systems expose no calendar provider even after the permission was granted.
                null
            }
            continuation.resume(result)
        }
    }
}

/** Whole-day markers must match the complete title. Unrelated appointments never change the timetable. */
internal class HolidayInference(private val year: Int) {
    private val statutory = HolidayDefaults.statutory(year)
    private val candidates = mutableMapOf<LocalDate, MutableSet<HolidayDay>>()

    fun add(title: String, start: LocalDate, endExclusive: LocalDate, calendarName: String = "") {
        if (title.length !in 1..96 || ChronoUnit.DAYS.between(start, endExclusive) !in 1L..16L) return
        val value = canonical(title)
        val mapped = if ('课' in value || "教学" in value) mapping.matchEntire(value) else null
        if (mapped != null) {
            if (start.year != year || endExclusive != start.plusDays(1)) return
            val (_, y, m, d, weekday) = mapped.destructured
            val source = runCatching { LocalDate.of(y.toIntOrNull() ?: year, m.toInt(), d.toInt()) }.getOrNull() ?: return
            if (source == start || kotlin.math.abs(ChronoUnit.DAYS.between(start, source)) > 31) return
            if (weekday.isNotEmpty() && "一二三四五六日"[source.dayOfWeek.value - 1] != weekday.single()) return
            add(start, HolidayDay(start.toString(), "调休", workday = true, teachingDate = source.toString()))
            return
        }
        val holiday = festivals.firstOrNull { value.startsWith(it) || value.endsWith(it) }
        val marker = if (holiday == null) value else value.replaceFirst(holiday, "")
        val named = holiday?.let { aliases[it] ?: it }
        val workday = marker in work
        val rest = marker in off
        if (!workday && !rest && !(marker.isEmpty() && named != null)) return
        if (named == null && canonical(calendarName).lowercase() !in calendars) return
        if (workday && endExclusive != start.plusDays(1)) return
        var date = start
        while (date < endExclusive) {
            if (date.year == year) {
                val legalName = statutory.entries.firstOrNull { date in it.value }?.key
                val name = named ?: legalName ?: "调休"
                val anchors = statutory[name]
                val nearby = anchors == null || anchors.any { kotlin.math.abs(ChronoUnit.DAYS.between(it, date)) <= 31 }
                val legal = legalName != null
                if (nearby && !(workday && legal) && (workday || rest || legal)) {
                    add(date, HolidayDay(date.toString(), if (legal) requireNotNull(legalName) else name,
                        statutory = legal, extraRest = !legal && rest, workday = workday))
                }
            }
            date = date.plusDays(1)
        }
    }

    private fun add(date: LocalDate, day: HolidayDay) {
        candidates.getOrPut(date) { linkedSetOf() }.add(day)
    }

    fun days(): List<HolidayDay> = candidates.toSortedMap().values.mapNotNull { entries ->
        if (entries.any { it.workday } && entries.any { !it.workday }) return@mapNotNull null
        val teachingDates = entries.mapNotNull { it.teachingDate }.distinct()
        if (teachingDates.size > 1) return@mapNotNull null
        val names = entries.map { it.name }.filter { it != "调休" }.distinct()
        if (names.size > 1) return@mapNotNull null
        entries.first().copy(name = names.singleOrNull() ?: "调休", teachingDate = teachingDates.singleOrNull())
    }

    private companion object {
        val aliases = mapOf("除夕" to "春节", "清明" to "清明节", "五一" to "劳动节", "国庆" to "国庆节",
            "中秋" to "中秋节", "端午" to "端午节")
        val festivals = HolidayDefaults.names + aliases.keys
        val calendars = setOf("中国节假日", "中国大陆节假日", "中国法定节假日", "中国节日", "节假日安排",
            "holidaysinchina", "chinaholidays", "chinesepublicholidays")
        val work = setOf("班", "上班", "补班", "调班", "调休上班", "调休补班", "工作日")
        val off = setOf("休", "休息", "放假", "假期", "休假", "放假调休", "调休放假", "调休", "休息日")
        val mapping = Regex(
            """(${festivals.joinToString("|")})?(?:学校|教学)?(?:补课|调休补课|补班|调课|调休)?(?:按|执行|补上|补|上|改上)""" +
                """(?:(\d{4})[年./-])?(\d{1,2})[月./-](\d{1,2})日?(?:周([一二三四五六日]))?(?:的)?(?:课|课表|课程|课表上课|课程上课|教学安排)""")
        val punctuation = Regex("""[\s\p{Z}【】\[\]():：·，,]""")
        fun canonical(value: String): String = Normalizer.normalize(value, Normalizer.Form.NFKC)
            .replace(punctuation, "").replace("星期", "周").replace('週', '周').replace("周天", "周日")
            .replace('節', '节').replace('國', '国').replace('慶', '庆').replace('勞', '劳').replace('動', '动')
            .replace('調', '调').replace('補', '补').replace('課', '课').replace('學', '学').replace('陸', '陆')
    }
}
