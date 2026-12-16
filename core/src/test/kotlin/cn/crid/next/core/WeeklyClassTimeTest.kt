package cn.crid.next.core

import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneOffset
import org.junit.Assert.assertEquals
import org.junit.Test

class WeeklyClassTimeTest {
    private val monday = LocalDate.of(2026, 9, 7)
    private val zone = ZoneOffset.UTC
    private val term = Semester("term", "Fall", monday.toString(), "2026-10-04", 4, listOf(
        Period(1, "08:00", "08:45"), Period(2, "09:00", "09:45"),
    ))
    private fun course(name: String, vararg lessons: Lesson, exam: Boolean = false) =
        Course(name = name, lessons = lessons.toList(), isExam = exam)
    private fun event(day: Long, from: String, to: String) =
        Lesson(date = monday.plusDays(day).toString(), startTime = from, endTime = to)
    private fun prepare(vararg courses: Course, settings: Settings = Settings(), holidays: HolidayCalendar = HolidayCalendar()) =
        ScheduleEngine.prepare(term, Plan(semesterId = term.id, name = "Week", courses = courses.toList()), settings, holidays)
    private fun WeeklyClassTime.at(day: Long, time: String) =
        progress(monday.plusDays(day).atTime(LocalTime.parse(time)).toInstant(zone))

    @Test fun countOnlyTheUnionOfTeachingPeriodsAndExamTimes() {
        val schedule = prepare(
            course("Class", Lesson(listOf(1), 1, 1, 2)),
            course("Exam", event(0, "09:15", "10:00"), event(2, "14:00", "14:45"), exam = true),
            course("Duplicate", event(0, "09:30", "09:55")),
            course("Other week", Lesson(listOf(2), 2, 1, 2)),
            course("Pending", Lesson(unscheduled = true)),
        )
        val week = schedule.weeklyClassTime(monday.plusDays(3), zone)
        fun check(day: Long, time: String, elapsed: Long) {
            val progress = week.at(day, time)
            assertEquals(150L, progress.totalMinutes)
            assertEquals(elapsed, progress.elapsedMinutes)
            assertEquals(elapsed * 100 / 150, progress.percent)
            assertEquals(elapsed / 150f, progress.fraction, .00001f)
        }
        check(0, "07:45", 0)
        check(0, "08:00", 0)
        check(0, "08:45", 45)
        check(0, "08:59", 45)
        check(0, "09:30", 75)
        check(0, "09:55", 100)
        check(0, "10:00", 105)
        check(1, "19:00", 105)
        check(2, "14:30", 135)
        check(2, "14:45", 150)
        check(6, "23:59", 150)
        assertEquals(0L, schedule.weeklyClassTime(monday.plusWeeks(1), zone).at(7, "07:00").percent)
    }

    @Test fun sundayFirstSkipsCancelledClassesAndIncludesAnExamOnTheHoliday() {
        val holiday = HolidayCalendar(days = listOf(HolidayDay(monday.toString(), "Holiday", statutory = true)))
        val schedule = prepare(
            course("Cancelled", Lesson(listOf(1), 1, 1, 2)),
            course("Exam", event(0, "09:00", "10:00"), exam = true),
            course("Sunday", event(6, "14:00", "16:00")),
            settings = Settings(weekStartsSunday = true, holidaysEnabled = true), holidays = holiday,
        )
        val first = schedule.weeklyClassTime(monday, zone)
        assertEquals(60L, first.at(0, "09:30").totalMinutes)
        assertEquals(50L, first.at(0, "09:30").percent)
        val second = schedule.weeklyClassTime(monday.plusDays(6), zone)
        assertEquals(120L, second.at(6, "14:30").totalMinutes)
        assertEquals(25L, second.at(6, "14:30").percent)
    }

    @Test fun makeUpAndAnExamDuringTheBreakUseTheActualCalendarDate() {
        val saturday = monday.plusDays(5)
        val holidays = HolidayCalendar(days = listOf(
            HolidayDay(monday.toString(), "Holiday", statutory = true),
            HolidayDay(saturday.toString(), "Workday", workday = true, teachingDate = monday.toString()),
        ))
        val schedule = prepare(
            course("Class", Lesson(listOf(1), 1, 1, 2)),
            course("Quiz", event(5, "08:45", "09:00"), exam = true),
            settings = Settings(makeupMode = MakeupMode.ON), holidays = holidays,
        )
        val week = schedule.weeklyClassTime(monday, zone)
        assertEquals(105L, week.at(0, "10:00").totalMinutes)
        assertEquals(0L, week.at(4, "22:00").elapsedMinutes)
        assertEquals(50L, week.at(5, "08:50").elapsedMinutes)
        assertEquals(100L, week.at(5, "09:45").percent)
    }

    @Test fun gapsAndEmptyWeeksNeverAdvance() {
        val schedule = prepare(course("Class", Lesson(listOf(1), 1, 1, 1), Lesson(listOf(1), 1, 2, 2)))
        val current = schedule.weeklyClassTime(monday, zone)
        assertEquals(50L, current.at(0, "08:50").percent)
        assertEquals(25L, current.at(0, "08:22:30").percent)
        val empty = schedule.weeklyClassTime(monday.plusWeeks(1), zone).at(9, "12:00")
        assertEquals(0L, empty.percent)
        assertEquals(0f, empty.fraction, 0f)
    }
}
