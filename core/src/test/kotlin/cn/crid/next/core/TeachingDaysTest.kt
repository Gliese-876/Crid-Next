package cn.crid.next.core

import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate
import kotlin.random.Random

class TeachingDaysTest {
    private val first = LocalDate.of(2026, 9, 2)
    private val term = Semester("s", "Term", first.toString(), first.plusDays(499).toString(), 72,
        listOf(Period(1, "08:00", "08:50"), Period(2, "09:00", "09:50")))

    @Test fun scheduledDaysAgreeWithDailyQueriesAcrossWeekBoundariesHolidaysAndFixedExams() {
        val random = Random(135)
        val courses = List(35) { index ->
            val weeks = listOf(1, 2, 63, 64, 65, 66, 71, 72) + List(12) { random.nextInt(1, 72) }
            Course("c$index", "Class $index", lessons = listOf(
                Lesson(weeks.shuffled(random), weekday = index % 7 + 1, startPeriod = 1, endPeriod = 1),
                Lesson(weeks = listOf(65, 64, 65), weekday = index % 7 + 1, startPeriod = 2, endPeriod = 2),
            ))
        }
        val holiday = first.plusWeeks(63)
        val exam = Course("exam", "Class 2", isExam = true, lessons = listOf(
            Lesson(date = holiday.toString(), weekday = holiday.dayOfWeek.value, startTime = "08:00", endTime = "09:30")))
        val plan = Plan("p", term.id, "Classes and exams", courses + exam)
        val calendar = HolidayCalendar(days = listOf(
            HolidayDay(holiday.toString(), "Rest", statutory = true),
            HolidayDay(holiday.plusDays(3).toString(), "Make-up", workday = true, teachingDate = holiday.toString()),
            HolidayDay(holiday.plusDays(4).toString(), "Extra rest", extraRest = true),
            HolidayDay("invalid", "Invalid", workday = true, teachingDate = first.toString()),
        ))
        for (sunday in listOf(false, true)) for (mode in MakeupMode.entries) {
            val settings = Settings(weekStartsSunday = sunday, makeupMode = mode, showOutOfWeek = true)
            val index = ScheduleEngine.prepare(term, plan, settings, calendar)
            val daily = (0L until 500).mapNotNull { offset ->
                val date = first.plusDays(offset)
                val expected = ScheduleEngine.occurrences(term, plan, date, settings, calendar)
                assertEquals(expected, index.occurrences(date))
                expected.filter { it.isActual }.takeIf { it.isNotEmpty() }
            }
            assertEquals(daily, index.actualDaysFrom(first.minusYears(2)).toList())
            assertEquals(daily.filter { it.first().date >= holiday }, index.actualDaysFrom(holiday).toList())
            assertFalse(index.actualDaysFrom(first.plusDays(500)).any())
            assertTrue(index.nextTeachingDayAfter(LocalDate.MAX).isEmpty())
            assertEquals(daily.first { it.first().date > holiday }, index.nextTeachingDayAfter(holiday))
        }
    }

    @Test(timeout = 2_000) fun lateSparseWeeksAndHugeSemesterGapsDoNotAllocateOrIterateThroughEmptyDays() {
        val monday = LocalDate.of(2026, 9, 7)
        val last = monday.plusWeeks(Int.MAX_VALUE - 1L)
        val semester = term.copy(startDate = monday.toString(), endDate = last.toString(), weeks = Int.MAX_VALUE)
        val weeks = mutableListOf(Int.MAX_VALUE, 65, 127, 64, 65, 1)
        val course = Course(name = "Rare", lessons = listOf(Lesson(weeks, 1, 1, 1)))
        val plan = Plan("p", semester.id, "Sparse", listOf(course))
        val schedule = ScheduleEngine.prepare(semester, plan, Settings(), HolidayCalendar())
        weeks.clear()
        val days = schedule.actualDaysFrom(monday)
        assertEquals(listOf(1, 64, 65, 127, Int.MAX_VALUE), days.map { it.single().week }.toList())
        assertEquals(last, schedule.actualDaysFrom(last).single().single().date)
        assertTrue(schedule.actualDaysFrom(last.plusDays(1)).none())
        assertEquals(monday.plusWeeks(64), schedule.actualDaysFrom(monday.plusWeeks(63).plusDays(1)).first().first().date)
    }

    @Test fun anUnoccupiedMakeupDateCanBeTheOnlyNextDay() {
        val sunday = first.plusDays(4)
        val plan = Plan("p", term.id, "Single class", listOf(
            Course(name = "Wednesday", lessons = listOf(Lesson(listOf(1), 3, 1, 1)))))
        val calendar = HolidayCalendar(days = listOf(
            HolidayDay(first.toString(), "Rest", statutory = true),
            HolidayDay(sunday.toString(), "Make-up", workday = true, teachingDate = first.toString()),
        ))
        val schedule = ScheduleEngine.prepare(term, plan, Settings(makeupMode = MakeupMode.ON), calendar)
        val makeup = schedule.actualDaysFrom(first).single().single()
        assertEquals(sunday, makeup.date)
        assertEquals(setOf(OccurrenceStatus.MAKEUP), makeup.statuses)
        assertTrue(schedule.actualDaysFrom(sunday.plusDays(1)).none())
    }
}
