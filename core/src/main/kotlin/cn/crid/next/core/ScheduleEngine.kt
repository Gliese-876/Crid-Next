package cn.crid.next.core

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId
import java.time.temporal.ChronoUnit
import java.time.temporal.TemporalAdjusters

/** Shared by the application, widgets, notifications and visual export. */
object ScheduleEngine {
    fun weekStart(date: LocalDate, weekStartsSunday: Boolean = false): LocalDate =
        date.with(TemporalAdjusters.previousOrSame(if (weekStartsSunday) DayOfWeek.SUNDAY else DayOfWeek.MONDAY))

    fun weekNumber(semester: Semester, date: LocalDate, weekStartsSunday: Boolean = false): Int? {
        val first = LocalDate.parse(semester.startDate)
        if (date.isBefore(first) || date.isAfter(LocalDate.parse(semester.endDate))) return null
        return (ChronoUnit.DAYS.between(weekStart(first, weekStartsSunday), weekStart(date, weekStartsSunday)) / 7L + 1L).toInt()
    }

    /** Reuse one prepared snapshot when displaying or scanning more than one day. */
    fun prepare(semester: Semester, plan: Plan, settings: Settings, calendar: HolidayCalendar): PreparedSchedule =
        PreparedSchedule(semester, plan, settings, calendar)

    fun occurrences(semester: Semester, plan: Plan, date: LocalDate, settings: Settings, calendar: HolidayCalendar): List<Occurrence> {
        if (plan.semesterId != semester.id || weekNumber(semester, date, settings.weekStartsSunday) == null) return emptyList()
        return PreparedSchedule(semester, plan, settings, calendar, date).occurrences(date)
    }

    fun lessonTimes(semester: Semester, lesson: Lesson): Pair<LocalTime, LocalTime>? {
        if (lesson.unscheduled) return null
        val start = lesson.startTime?.let(DataValidator::parseTime)
            ?: semester.periods.firstOrNull { it.number == lesson.startPeriod }?.start?.let(DataValidator::parseTime)
            ?: return null
        val end = lesson.endTime?.let(DataValidator::parseTime)
            ?: semester.periods.firstOrNull { it.number == lesson.endPeriod }?.end?.let(DataValidator::parseTime)
            ?: return null
        if (!start.isBefore(end)) return null
        return start to end
    }
}

/** An immutable schedule index. A new instance picks up changes to courses, settings or holidays. */
class PreparedSchedule internal constructor(
    semester: Semester, plan: Plan, private val settings: Settings, calendar: HolidayCalendar,
    private val queryDate: LocalDate? = null,
) {
    private val matchesSemester = plan.semesterId == semester.id
    private val periods = semester.periods
    private val first = if (matchesSemester) LocalDate.parse(semester.startDate) else LocalDate.MIN
    private val last = if (matchesSemester) LocalDate.parse(semester.endDate) else LocalDate.MIN
    private val firstWeek = if (matchesSemester) ScheduleEngine.weekStart(first, settings.weekStartsSunday) else first
    private val holidays = buildMap {
        if (settings.holidaysEnabled) calendar.days.forEach { if (it.date !in this) put(it.date, it) }
    }
    private val queryDay = queryDate?.let(::resolveDay)
    private val recurring = mutableMapOf<Int, MutableList<ScheduledLesson>>()
    // Most terms fit into a single word per lesson. The union per weekday lets
    // Today and reminders skip weeks with no teaching without expanding dates.
    private val weekdays = if (queryDate == null) LongArray(8) else null
    private var hasLaterWeeks = false
    private val dated = mutableMapOf<String, MutableList<ScheduledLesson>>()

    private data class ScheduledLesson(
        val course: Course, val lesson: Lesson, val start: LocalTime, val end: LocalTime,
        val courseKey: String, val order: Int, val weekMask: Long, val laterWeeks: IntArray?,
    )

    private fun ScheduledLesson.includesWeek(week: Int): Boolean = when {
        queryDate != null -> week in lesson.weeks
        week in 1..Long.SIZE_BITS -> weekMask and (1L shl (week - 1)) != 0L
        else -> laterWeeks != null && laterWeeks.binarySearch(week) >= 0
    }

    private data class TeachingDay(
        val dateText: String, val displayWeek: Int, val sourceWeek: Int, val weekday: Int,
        val isMakeup: Boolean, val onHoliday: Boolean, val holidayName: String?,
    )

    init {
        if (matchesSemester && (queryDate == null || queryDay != null)) {
            val times = LessonTimeResolver(semester)
            var order = 0
            plan.courses.forEach { course ->
                var key: String? = null
                course.lessons.forEach lessonLoop@ { lesson ->
                    // A one-day request only resolves records relevant to its teaching date.
                    if (queryDay != null) {
                        val matchesDay = lesson.date?.let { it == queryDay.dateText } ?: (lesson.weekday == queryDay.weekday)
                        if (!matchesDay) return@lessonLoop
                    }
                    val time = times.resolve(lesson)
                    if (time != null) {
                        val name = key ?: course.identityKey().also { key = it }
                        var mask = 0L
                        var later: IntArray? = null
                        if (weekdays != null && lesson.date == null && lesson.weekday in 1..7) {
                            var extended = false
                            for (week in lesson.weeks) {
                                if (week in 1..Long.SIZE_BITS) mask = mask or (1L shl (week - 1))
                                else if (week > Long.SIZE_BITS) extended = true
                            }
                            weekdays[lesson.weekday] = weekdays[lesson.weekday] or mask
                            if (extended) {
                                // A few far-apart weeks must not allocate an array the length of the term.
                                later = lesson.weeks.toIntArray().apply { sort() }
                                hasLaterWeeks = true
                            }
                        }
                        val record = ScheduledLesson(course, lesson, time.first, time.second, name, order++, mask, later)
                        if (lesson.date != null) dated.getOrPut(lesson.date) { mutableListOf() }.add(record)
                        else recurring.getOrPut(lesson.weekday) { mutableListOf() }.add(record)
                    }
                }
            }
            recurring.values.forEach { it.sortWith(scheduledOrder) }
            dated.values.forEach { it.sortWith(scheduledOrder) }
        }
    }

    private fun weekNumber(date: LocalDate): Int? =
        if (!matchesSemester || date.isBefore(first) || date.isAfter(last)) null
        else (ChronoUnit.DAYS.between(firstWeek, date) / 7L + 1L).toInt()

    /** Week headers include calendar dates outside the semester, even when there are no lessons. */
    fun isHoliday(date: LocalDate): Boolean = isHoliday(holidays[date.toString()])

    private fun isHoliday(day: HolidayDay?): Boolean =
        day != null && (day.statutory || (day.extraRest && settings.makeupMode != MakeupMode.OFF))

    private fun resolveDay(date: LocalDate): TeachingDay? {
        val displayWeek = weekNumber(date) ?: return null
        val dateText = date.toString()
        val day = holidays[dateText]
        val onHoliday = isHoliday(day)
        val teachingDate = if (settings.holidaysEnabled && settings.makeupMode == MakeupMode.ON && day?.workday == true)
            day.teachingDate?.let { runCatching { LocalDate.parse(it) }.getOrNull() } else null
        val mappedWeek = teachingDate?.let(::weekNumber)
        // Unconfirmed or out-of-semester mappings never invent make-up classes.
        val sourceDate = teachingDate.takeIf { mappedWeek != null } ?: date
        return TeachingDay(dateText, displayWeek, mappedWeek ?: displayWeek, sourceDate.dayOfWeek.value,
            sourceDate != date, onHoliday, day?.name.takeIf { onHoliday })
    }

    fun nextTeachingDayAfter(date: LocalDate): List<Occurrence> =
        if (date >= last) emptyList() else actualDaysFrom(date.plusDays(1)).firstOrNull().orEmpty()

    /**
     * Yield real classes and exams in date order. The caller can stop at the first
     * teaching day or once it has filled its alarm budget. Holiday cancellation and
     * classroom changes are resolved in the same place as for the weekly grid.
     */
    fun actualDaysFrom(start: LocalDate): Sequence<List<Occurrence>> = sequence {
        if (!matchesSemester || start > last) return@sequence
        if (queryDate != null) {
            if (queryDate >= start) occurrences(queryDate, actualOnly = true).takeIf { it.isNotEmpty() }?.let { yield(it) }
            return@sequence
        }
        val earliest = maxOf(first, start)
        val special = sortedSetOf<LocalDate>()
        fun addDate(value: String) {
            val date = DataValidator.parseDate(value) ?: return
            if (date >= earliest && date <= last) special.add(date)
        }
        dated.keys.forEach(::addDate)
        if (settings.makeupMode == MakeupMode.ON) {
            for (day in holidays.values) if (day.workday && day.teachingDate != null) addDate(day.date)
        }
        val exceptions = special.iterator()
        var nextSpecial = if (exceptions.hasNext()) exceptions.next() else null
        val end = last.toEpochDay()
        var cursor = earliest.toEpochDay()
        while (cursor <= end) {
            val candidate = nextRecurringDay(cursor, nextSpecial?.toEpochDay() ?: (end + 1))
            if (candidate > end) break
            val date = LocalDate.ofEpochDay(candidate)
            if (date == nextSpecial) nextSpecial = if (exceptions.hasNext()) exceptions.next() else null
            val actual = occurrences(date, actualOnly = true)
            if (actual.isNotEmpty()) yield(actual)
            cursor = candidate + 1
        }
    }

    private fun nextRecurringDay(cursor: Long, limit: Long): Long {
        val masks = weekdays ?: return limit
        val anchor = firstWeek.toEpochDay()
        var next = limit
        for ((weekday, entries) in recurring) {
            if (weekday !in 1..7) continue
            val offset = if (settings.weekStartsSunday) weekday % 7 else weekday - 1
            val base = anchor + offset
            // Zero-based index of the first occurrence of this weekday on or after cursor.
            val skip = (cursor - base + 6) / 7
            val remaining = if (skip < Long.SIZE_BITS) masks[weekday] and (-1L shl skip.toInt()) else 0L
            if (remaining != 0L) {
                next = minOf(next, base + remaining.countTrailingZeroBits() * 7L)
            } else if (hasLaterWeeks && skip < Int.MAX_VALUE && base + Long.SIZE_BITS * 7L < next) {
                val from = maxOf(Long.SIZE_BITS, skip.toInt()) + 1
                for (entry in entries) {
                    val weeks = entry.laterWeeks ?: continue
                    val index = weeks.binarySearch(from).let { if (it >= 0) it else it.inv() }
                    if (index < weeks.size) next = minOf(next, base + (weeks[index] - 1L) * 7L)
                }
            }
            if (next == cursor) break
        }
        return next
    }

    fun occurrences(date: LocalDate): List<Occurrence> = occurrences(date, actualOnly = false)

    fun weeklyClassTime(date: LocalDate, zone: ZoneId): WeeklyClassTime {
        val start = ScheduleEngine.weekStart(date, settings.weekStartsSunday)
        val events = (0L..6L).flatMap { occurrences(start.plusDays(it), actualOnly = true) }
        return WeeklyClassTime(events, periods, zone)
    }

    private fun occurrences(date: LocalDate, actualOnly: Boolean): List<Occurrence> {
        val day = (if (queryDate == null) resolveDay(date) else queryDay?.takeIf { date == queryDate }) ?: return emptyList()
        val weekly = recurring[day.weekday].orEmpty()
        val fixed = dated[day.dateText].orEmpty()
        if (weekly.isEmpty() && fixed.isEmpty()) return emptyList()
        val datedStatuses = if (day.onHoliday) holiday else emptySet()
        val weeklyStatuses = if (day.isMakeup) datedStatuses + OccurrenceStatus.MAKEUP else datedStatuses
        val inactiveStatuses = if (weeklyStatuses.isEmpty()) outOfWeek else outOfWeek + weeklyStatuses
        // Both inputs are already ordered. Merge them while preserving source order for equal slots.
        var weeklyIndex = 0
        var fixedIndex = 0
        return buildList(weekly.size + fixed.size) {
            while (weeklyIndex < weekly.size || fixedIndex < fixed.size) {
                val useWeekly = fixedIndex == fixed.size || (weeklyIndex < weekly.size &&
                    scheduledOrder.compare(weekly[weeklyIndex], fixed[fixedIndex]) <= 0)
                val record = if (useWeekly) weekly[weeklyIndex++] else fixed[fixedIndex++]
                val statuses = when {
                    // An explicitly announced exam takes place even when ordinary classes are suspended.
                    record.course.isExam && !useWeekly -> emptySet()
                    actualOnly && day.onHoliday -> continue
                    !useWeekly -> datedStatuses
                    record.includesWeek(day.sourceWeek) -> weeklyStatuses
                    !actualOnly && settings.showOutOfWeek -> inactiveStatuses
                    else -> continue
                }
                add(Occurrence(record.course, record.lesson, date, record.start, record.end,
                    if (useWeekly) day.sourceWeek else day.displayWeek, statuses,
                    if (record.course.isExam) null else day.holidayName))
            }
        }
    }

    private companion object {
        val holiday = setOf(OccurrenceStatus.HOLIDAY)
        val outOfWeek = setOf(OccurrenceStatus.OUT_OF_WEEK)
        val scheduledOrder = Comparator<ScheduledLesson> { a, b ->
            when {
                a.start != b.start -> a.start.compareTo(b.start)
                a.course.isExam != b.course.isExam -> if (a.course.isExam) -1 else 1
                a.end != b.end -> a.end.compareTo(b.end)
                a.courseKey != b.courseKey -> a.courseKey.compareTo(b.courseKey)
                else -> a.order.compareTo(b.order)
            }
        }
    }
}

/** Resolve period numbers and clock strings once per batch, retaining the first duplicate period. */
internal class LessonTimeResolver(semester: Semester) {
    private val periods = buildMap { semester.periods.forEach { if (it.number !in this) put(it.number, it) } }
    private val parsedTimes = mutableMapOf<String, LocalTime?>()

    private fun parse(value: String): LocalTime? {
        if (value !in parsedTimes) parsedTimes[value] = DataValidator.parseTime(value)
        return parsedTimes[value]
    }

    fun resolve(lesson: Lesson): Pair<LocalTime, LocalTime>? {
        if (lesson.unscheduled) return null
        val start = lesson.startTime?.let(::parse)
            ?: periods[lesson.startPeriod]?.start?.let(::parse)
            ?: return null
        val end = lesson.endTime?.let(::parse)
            ?: periods[lesson.endPeriod]?.end?.let(::parse)
            ?: return null
        if (!start.isBefore(end)) return null
        return start to end
    }
}
