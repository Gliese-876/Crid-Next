package cn.crid.next.platform

import cn.crid.next.core.AppState
import cn.crid.next.core.DisplayCourse
import cn.crid.next.core.HolidayCalendar
import cn.crid.next.core.Occurrence
import cn.crid.next.core.ScheduleEngine
import cn.crid.next.core.displayCourses
import cn.crid.next.core.isInProgress
import cn.crid.next.core.upcoming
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
        val groups by lazy(LazyThreadSafetyMode.NONE) { displayCourses(occurrences) }
        val courses by lazy(LazyThreadSafetyMode.NONE) { groups.map { it.representative } }
    }
    private val days = mutableMapOf<LocalDate, Day>()

    private fun day(date: LocalDate) = days.getOrPut(date) { Day(schedule?.occurrences(date).orEmpty()) }

    fun occurrences(date: LocalDate): List<Occurrence> = day(date).occurrences

    fun courses(date: LocalDate): List<Occurrence> = day(date).courses

    private var following: Pair<LocalDate, Occurrence?>? = null

    /** Only the dedicated next-class presets look beyond midnight. The result,
     * including the end of the term, is shared across sizes in one refresh. */
    fun nextClass(date: LocalDate, now: LocalTime): Occurrence? {
        at(date, now).focus(1).firstOrNull()?.let { return it }
        val previous = following
        if (previous?.first == date) return previous.second
        val future = displayCourses(schedule?.nextTeachingDayAfter(date).orEmpty())
            .minWithOrNull(compareBy<DisplayCourse> { it.representative.start }
                .thenBy { !it.representative.course.isExam })?.representative
        following = date to future
        return future
    }

    private var current: WidgetAgenda? = null

    fun at(date: LocalDate, now: LocalTime): WidgetAgenda =
        current?.takeIf { it.date == date && it.now == now }
            ?: WidgetAgenda(day(date).groups, date, now).also { current = it }
}

/** The active rows and compact previews use the same raw period boundaries as the app. */
internal class WidgetAgenda(
    private val groups: List<DisplayCourse>, val date: LocalDate, val now: LocalTime,
) {
    private val active = buildList {
        for (group in groups) {
            if (group.representative.start > now) break
            if (group.isInProgress(date, now)) add(group.representative)
        }
        if (size > 1) sortBy { !it.course.isExam }
    }
    private val compact by lazy(LazyThreadSafetyMode.NONE) {
        // Only a merged card in a break can resume out of start order. Stop after
        // the two compact slots are known and no later start can displace them.
        val slots = active.take(2).toMutableList()
        if (slots.size < 2) for (group in groups) {
            if (slots.size == 2 && group.representative.start > slots.last().start) break
            val next = group.upcoming(date, now) ?: continue
            val position = slots.indexOfFirst {
                next.start < it.start || next.start == it.start && next.course.isExam && !it.course.isExam
            }
            if (position >= 0) {
                if (slots.size == 2) slots.removeAt(1)
                slots.add(position, next)
            } else if (slots.size < 2) slots.add(next)
        }
        slots
    }
    // A joined card can cover a recess. During that recess its next real period
    // starts later than the card and possibly later than a different event.
    val remaining by lazy(LazyThreadSafetyMode.NONE) {
        active + groups.mapNotNull { it.upcoming(date, now) }
            .sortedWith(compareBy<Occurrence> { it.start }.thenBy { !it.course.isExam })
    }
    val primary: Occurrence? get() = active.firstOrNull()

    // Compare the projected objects from this refresh, never just a title or a merged time span.
    fun contains(course: Occurrence): Boolean = active.any { it === course }

    fun resumesAt(course: Occurrence): LocalTime? {
        if (course.date != date || now < course.start || now >= course.end || contains(course)) return null
        return groups.firstOrNull { it.representative === course }?.upcoming(date, now)?.start
    }

    fun focus(limit: Int): List<Occurrence> = if (compact.size <= limit) compact else compact.take(limit)

    /** Keep the agenda chronological, reserving slots for ongoing exams and classes first. */
    fun visible(courses: List<Occurrence>, limit: Int): List<Occurrence> {
        if (courses.size <= limit) return courses
        if (limit <= 0) return emptyList()
        if (courses.first().date != date) return courses.take(limit)
        // A weekly column may be showing just one set of simultaneous meetings.
        val selected = active.asSequence().filter { live -> courses.any { it === live } }
            .take(limit).toMutableList()
        for (course in courses) {
            if (selected.size == limit) break
            if (course.isActual && course.end > now && !contains(course)) selected += course
        }
        for (course in courses) {
            if (selected.size == limit) break
            if (!course.isActual || course.end <= now) selected += course
        }
        return selected.sortedBy { it.start }
    }

    /** A busy Monday must not exhaust the remote collection before today's entries. */
    fun weekLimits(byDay: Map<LocalDate, List<Occurrence>>, maximum: Int): Map<LocalDate, Int> {
        val limits = byDay.mapValuesTo(linkedMapOf()) { 0 }
        var available = maximum
        val reserved = minOf(active.size, maximum)
        limits[date] = reserved
        available -= reserved
        while (available > 0) {
            val before = available
            for ((day, entries) in byDay) {
                val shown = limits.getValue(day)
                if (shown < entries.size) {
                    limits[day] = shown + 1
                    if (--available == 0) break
                }
            }
            if (available == before) break
        }
        return limits
    }
}

internal data class WidgetRefresh(val time: Instant, val atClassBoundary: Boolean = false)

/** Keep raw period boundaries even when the widget draws consecutive periods as one class. */
internal fun nextRefreshAt(now: Instant, zone: ZoneId, occurrences: List<Occurrence>, recheck: Instant?): WidgetRefresh {
    val local = now.atZone(zone)
    val day = local.toLocalDate()
    val midnight = day.plusDays(1).atStartOfDay(zone).toInstant()
    var next = midnight
    for (item in occurrences) {
        if (!item.isActual || item.date != day) continue
        // Retain the current UTC offset in a repeated wall-clock hour, like ScheduleClock.
        val start = local.with(item.start).toInstant()
        val end = local.with(item.end).toInstant()
        if (start > now && start < next) next = start
        if (end > now && end < next) next = end
    }
    val transition = if (occurrences.isEmpty()) null else zone.rules.nextTransition(now)?.instant
    val check = minOf(recheck ?: Instant.MAX, transition ?: Instant.MAX)
    return if (check < next) WidgetRefresh(check)
        else WidgetRefresh(next, atClassBoundary = next < midnight)
}
