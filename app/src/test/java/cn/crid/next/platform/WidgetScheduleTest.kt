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
        assertEquals(1, schedule.courses(today).size)
        assertSame(events, schedule.occurrences(today))
        assertEquals(at("08:45"), nextRefreshAt(at("08:00"), zone, events, null))
        assertEquals(at("09:00"), nextRefreshAt(at("08:45"), zone, events, null))
        assertEquals(at("08:46"), nextRefreshAt(at("08:45"), zone, events, at("08:46")))
        assertEquals(at("09:45"), nextRefreshAt(at("09:00"), zone, events, at("10:00")))
        val holiday = events.map { it.copy(statuses = setOf(OccurrenceStatus.HOLIDAY)) }
        val midnight = today.plusDays(1).atStartOfDay(zone).toInstant()
        assertEquals(midnight, nextRefreshAt(at("07:00"), zone, holiday, null))
        assertEquals(midnight, nextRefreshAt(at("09:45"), zone, events, null))
    }

    @Test fun midnightRefreshUsesTheNextLocalDayDuringDaylightSavingChanges() {
        val zone = ZoneId.of("America/New_York")
        for (day in listOf(LocalDate.parse("2026-03-08"), LocalDate.parse("2026-11-01"))) {
            val now = day.atStartOfDay(zone).toInstant()
            assertEquals(day.plusDays(1).atStartOfDay(zone).toInstant(), nextRefreshAt(now, zone, emptyList(), null))
        }
    }

    @Test fun repeatedWidgetVariantsReuseTheSameGroupedDay() {
        val schedule = WidgetSchedule(state, HolidayCalendar())
        val courses = schedule.courses(today)
        assertEquals(1, courses.size)
        assertEquals(LocalTime.of(8, 0), courses.single().start)
        assertEquals(LocalTime.of(9, 45), courses.single().end)
        assertSame(courses, schedule.courses(today))
        val tomorrow = schedule.courses(today.plusDays(1))
        assertTrue(tomorrow.isEmpty())
        assertSame(tomorrow, schedule.courses(today.plusDays(1)))
    }

    @Test fun aRunningExamTakesTheCompactSlotUntilItEnds() {
        val exam = Course("exam", "Class", isExam = true, lessons = listOf(
            Lesson(date = today.toString(), startTime = "08:30", endTime = "09:30", location = "B202")))
        val schedule = WidgetSchedule(state.copy(plans = listOf(plan.copy(courses = plan.courses + exam))), HolidayCalendar())
        assertEquals(2, schedule.courses(today).size)
        assertEquals("c", schedule.focus(today, LocalTime.of(8, 29), 1).single().course.id)
        assertEquals(listOf("exam", "c"), schedule.focus(today, LocalTime.of(8, 30), 2).map { it.course.id })
        assertEquals("c", schedule.focus(today, LocalTime.of(9, 30), 1).single().course.id)
    }

    @Test fun nextRefreshUsesChangedHolidayAndPlanWithoutReusingOldCourses() {
        val original = WidgetSchedule(state, HolidayCalendar()).courses(today).single()
        val holiday = HolidayCalendar(days = listOf(HolidayDay(today.toString(), "Rest", statutory = true)))
        val holidayCourses = WidgetSchedule(state, holiday).courses(today)
        assertTrue(original.isActual)
        assertFalse(holidayCourses.single().isActual)
        val editedPlan = plan.copy(courses = listOf(plan.courses.single().copy(
            lessons = lessons.map { it.copy(location = "B202") })))
        val edited = WidgetSchedule(state.copy(plans = listOf(editedPlan)), HolidayCalendar()).courses(today).single()
        assertEquals("A101", original.lesson.location)
        assertEquals("B202", edited.lesson.location)
        assertTrue(WidgetSchedule(state.copy(plans = emptyList()), HolidayCalendar()).courses(today).isEmpty())
    }
}
