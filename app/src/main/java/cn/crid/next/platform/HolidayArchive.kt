package cn.crid.next.platform

import cn.crid.next.core.HolidayCalendar
import cn.crid.next.core.HolidayDay
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import kotlinx.serialization.Serializable

/** The calendar fallback is stored separately so removing access never discards a verified notice. */
@Serializable
internal data class HolidayArchive(
    val official: List<HolidayCalendar> = emptyList(),
    val inferred: List<HolidayDay> = emptyList(),
    val checkedAt: Long = 0,
    val requested: List<Int> = emptyList(),
    val received: List<Int> = emptyList(),
    val checkedOffline: Boolean = false,
) {
    private fun byYear() = (HolidayDefaults.bundled + official).associateBy { it.year }

    fun effective(allowCalendar: Boolean): HolidayCalendar {
        val calendars = byYear()
        val days = calendars.values.flatMap { it.days }.associateByTo(sortedMapOf()) { it.date }
        val used = mutableListOf<HolidayDay>()
        if (allowCalendar) for (candidate in inferred) {
            val existing = days[candidate.date]
            // National workdays do not imply which day's lessons the school will teach.
            // A specifically named substitute can fill an empty slot, but cannot cancel a verified day.
            val day = when {
                existing?.workday == true && existing.teachingDate == null && candidate.teachingDate != null ->
                    existing.copy(teachingDate = candidate.teachingDate)
                existing != null -> continue
                candidate.date.take(4).toIntOrNull() !in calendars || candidate.teachingDate != null -> candidate
                else -> continue
            }
            days[day.date] = day
            used += day
        }
        val latest = official.maxByOrNull { it.syncedAt.orEmpty() }
        return HolidayCalendar(year = calendars.keys.max(), days = days.values.toList(), syncedAt = latest?.syncedAt,
            source = latest?.source.orEmpty(), calendarDates = used, checkedAt = checkedAt, receivedYears = received)
    }

    fun due(years: List<Int>, now: Instant, online: Boolean = false): Boolean {
        if (online && checkedOffline) return true
        if (requested != years || checkedAt <= 0) return true
        val elapsed = Duration.between(Instant.ofEpochMilli(checkedAt), now)
        return elapsed.isNegative || elapsed >= Duration.ofHours(if (received == years) 24L else 6L)
    }

    suspend fun refresh(
        years: List<Int>, now: Instant,
        fetch: suspend (Int) -> HolidayCalendar?,
        calendar: (suspend (Int) -> List<HolidayDay>?)?,
    ): HolidayArchive {
        val saved = official.associateByTo(sortedMapOf()) { it.year }
        val local = if (calendar == null) mutableListOf() else inferred.toMutableList()
        val successes = mutableListOf<Int>()
        for (year in years.distinct()) {
            val notice = fetch(year)
            if (notice != null && notice.year == year && notice.days.isNotEmpty()) {
                val prior = saved[year] ?: HolidayDefaults.calendar(year)
                saved[year] = HolidaySync.refreshed(prior, notice, notice.source, now)
                local.removeAll { it.date.startsWith("$year-") }
                successes += year
            } else {
                // An unavailable calendar provider must not erase a previously valid offline result.
                val events = calendar?.invoke(year) ?: continue
                local.removeAll { it.date.startsWith("$year-") }
                local += events.filter { it.date.startsWith("$year-") }
            }
        }
        return HolidayArchive(saved.values.toList(), local.sortedBy { it.date }, now.toEpochMilli(), years, successes)
    }

    companion object {
        fun targetYears(today: LocalDate): List<Int> = buildList {
            add(today.year)
            // Autumn terms cross New Year. Check for the next notice as soon as the term starts.
            if (today.monthValue >= 9) add(today.year + 1)
        }
    }
}
