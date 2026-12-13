package cn.crid.next.platform

import cn.crid.next.core.AppState
import cn.crid.next.core.HolidayCalendar
import cn.crid.next.core.Occurrence
import cn.crid.next.core.ScheduleEngine
import cn.crid.next.core.displayCourses
import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId

/** One immutable input snapshot shared by all widget instances and sizes in a refresh. */
internal class WidgetSchedule(state: AppState, calendar: HolidayCalendar) {
    private val schedule by lazy(LazyThreadSafetyMode.NONE) {
        val semester = state.semester
        val plan = state.plan
        if (semester == null || plan == null) null
        else ScheduleEngine.prepare(semester, plan, state.settings, calendar)
    }
    private class Day(val occurrences: List<Occurrence>) {
        val courses by lazy(LazyThreadSafetyMode.NONE) {
            displayCourses(occurrences).map { it.representative }
        }
    }
    private val days = mutableMapOf<LocalDate, Day>()

    private fun day(date: LocalDate) = days.getOrPut(date) { Day(schedule?.occurrences(date).orEmpty()) }

    fun occurrences(date: LocalDate): List<Occurrence> = day(date).occurrences

    fun courses(date: LocalDate): List<Occurrence> = day(date).courses

    /** A running exam stays visible even if a longer class started earlier. */
    fun focus(date: LocalDate, now: LocalTime, maximum: Int): List<Occurrence> {
        val available = courses(date).asSequence().filter { it.isActual && it.end > now }
        val exams = available.takeWhile { it.start <= now }.filter { it.course.isExam }
        val rest = available.filterNot { it.course.isExam && it.start <= now }
        return (exams + rest).take(maximum).toList()
    }
}

/** Keep raw period boundaries even when the widget draws consecutive periods as one class. */
internal fun nextRefreshAt(now: Instant, zone: ZoneId, occurrences: List<Occurrence>, recheck: Instant?): Instant {
    val day = now.atZone(zone).toLocalDate()
    var next = day.plusDays(1).atStartOfDay(zone).toInstant()
    for (item in occurrences) {
        if (!item.isActual) continue
        val start = day.atTime(item.start).atZone(zone).toInstant()
        val end = day.atTime(item.end).atZone(zone).toInstant()
        if (start > now && start < next) next = start
        if (end > now && end < next) next = end
    }
    return if (recheck == null) next else minOf(next, recheck)
}
