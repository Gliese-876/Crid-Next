package cn.crid.next.platform

import cn.crid.next.core.*
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId

class WidgetScheduleTest {
    private val today = LocalDate.parse("2026-10-12")
    private val semester = Semester("s", "Fall", "2026-10-12", "2026-10-31", 3,
        listOf(Period(1, "08:00", "08:45"), Period(2, "09:00", "09:45")))
    private val lessons = (1..2).map { period ->
        Lesson(weeks = listOf(1), weekday = 1, startPeriod = period, endPeriod = period, location = "A101")
    }
    private val plan = Plan("p", "s", "Plan", listOf(Course("c", "Class", lessons = lessons)))
    private val state = AppState(listOf(semester), listOf(plan), "s", "p")

    @Test fun refreshPreservesRawPeriodBoundariesAndAnyEarlierReminderCheck() {
        val schedule = WidgetSchedule(state, HolidayCalendar())
        val zone = ZoneId.of("Asia/Shanghai")
        fun at(value: String) = today.atTime(LocalTime.parse(value)).atZone(zone).toInstant()
        val events = schedule.occurrences(today)
        assertEquals(2, events.size)
        assertSame(events, schedule.occurrences(today))
        assertEquals(WidgetRefresh(at("08:45"), true), nextRefreshAt(at("08:00"), zone, events, null))
        assertEquals(WidgetRefresh(at("09:00"), true), nextRefreshAt(at("08:45"), zone, events, null))
        assertEquals(WidgetRefresh(at("08:46")), nextRefreshAt(at("08:45"), zone, events, at("08:46")))
        assertEquals(WidgetRefresh(at("09:45"), true), nextRefreshAt(at("09:00"), zone, events, at("10:00")))
        val holiday = events.map { it.copy(statuses = setOf(OccurrenceStatus.HOLIDAY)) }
        val midnight = today.plusDays(1).atStartOfDay(zone).toInstant()
        assertEquals(WidgetRefresh(midnight), nextRefreshAt(at("07:00"), zone, holiday, null))
        assertEquals(WidgetRefresh(midnight), nextRefreshAt(at("09:45"), zone, events, null))
    }

    @Test fun midnightRefreshUsesTheNextLocalDayDuringDaylightSavingChanges() {
        val zone = ZoneId.of("America/New_York")
        for (day in listOf(LocalDate.parse("2026-03-08"), LocalDate.parse("2026-11-01"))) {
            val now = day.atStartOfDay(zone).toInstant()
            assertEquals(WidgetRefresh(day.plusDays(1).atStartOfDay(zone).toInstant()), nextRefreshAt(now, zone, emptyList(), null))
        }
        // After the clocks move back, the second 01:30 is still ahead.
        val sunday = LocalDate.parse("2026-11-01")
        val repeated = WidgetSchedule(state, HolidayCalendar()).occurrences(today).first().copy(
            date = sunday, start = LocalTime.of(1, 30), end = LocalTime.of(1, 50))
        val now = sunday.atTime(1, 15).atZone(zone).withLaterOffsetAtOverlap().toInstant()
        assertEquals(WidgetRefresh(now.plusSeconds(900), true), nextRefreshAt(now, zone, listOf(repeated), null))
    }

    @Test fun nextRefreshUsesChangedHolidayAndPlanWithoutReusingOldCourses() {
        val original = WidgetSchedule(state, HolidayCalendar()).occurrences(today).first()
        val holiday = HolidayCalendar(days = listOf(HolidayDay(today.toString(), "Rest", statutory = true)))
        val holidayCourses = WidgetSchedule(state, holiday).occurrences(today)
        assertTrue(original.isActual)
        assertTrue(holidayCourses.size == 2 && holidayCourses.none { it.isActual })
        val editedPlan = plan.copy(courses = listOf(plan.courses.single().copy(
            lessons = lessons.map { it.copy(location = "B202") })))
        val edited = WidgetSchedule(state.copy(plans = listOf(editedPlan)), HolidayCalendar()).occurrences(today).first()
        assertEquals("A101", original.lesson.location)
        assertEquals("B202", edited.lesson.location)
        assertTrue(WidgetSchedule(state.copy(plans = emptyList()), HolidayCalendar()).occurrences(today).isEmpty())
    }
}
