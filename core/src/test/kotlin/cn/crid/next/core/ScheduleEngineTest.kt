package cn.crid.next.core

import java.time.DayOfWeek
import java.time.LocalDate
import java.time.LocalTime
import org.junit.Assert.*
import org.junit.Test
import kotlin.random.Random

class ScheduleEngineTest {
    private val semester = Semester(
        id = "semester", name = "秋季", startDate = "2026-09-02", endDate = "2026-10-13", weeks = 6,
        periods = listOf(Period(1, "08:00", "08:45"), Period(2, "09:00", "09:45"), Period(3, "10:00", "10:45")),
    )

    @Test fun `teaching weeks include both partial ends under the selected week start`() {
        val first = date(semester.startDate)
        assertEquals(date("2026-08-31"), ScheduleEngine.weekStart(first))
        assertEquals(date("2026-08-30"), ScheduleEngine.weekStart(first, true))
        val dates = listOf("2026-09-01", "2026-09-02", "2026-09-06", "2026-09-07", "2026-10-13", "2026-10-14")
        assertEquals(listOf(null, 1, 1, 2, 7, null), dates.map { ScheduleEngine.weekNumber(semester, date(it)) })
        assertEquals(listOf(null, 1, 2, 2, 7, null), dates.map { ScheduleEngine.weekNumber(semester, date(it), true) })

        val partial = semester.copy(endDate = "2026-09-08", weeks = 1)
        val sunday = semester.copy(startDate = "2026-09-06", endDate = "2026-10-03", weeks = 4)
        for ((term, week) in listOf(partial to 2, sunday to 4)) {
            val day = date(term.endDate).with(DayOfWeek.MONDAY)
            val settings = Settings(weekStartsSunday = term == sunday, showOutOfWeek = false)
            val source = plan(lesson(weeks = listOf(week)))
            assertEquals(week, ScheduleEngine.occurrences(term, source, day, settings, HolidayCalendar()).single().week)
        }
    }

    @Test fun `single day and explicit time queries avoid unrelated indexes`() {
        fun <T> unvisited(label: String) = object : AbstractList<T>() {
            override val size: Int get() = error("Accessed unrelated $label")
            override fun get(index: Int): T = error("Accessed unrelated $label")
        }
        val empty = plan(lesson()).copy(courses = unvisited("courses"))
        for (day in listOf("2026-09-01", "2026-10-14")) assertTrue(occurrences(empty, day).isEmpty())
        val unrelated = semester.copy(id = "other", startDate = "invalid", endDate = "invalid")
        val monday = date("2026-09-07")
        assertTrue(ScheduleEngine.occurrences(unrelated, empty, monday, Settings(), HolidayCalendar()).isEmpty())
        assertTrue(ScheduleEngine.prepare(unrelated, empty, Settings(), HolidayCalendar()).occurrences(monday).isEmpty())

        val clock = Lesson(startTime = "09:00", endTime = "10:00")
        val term = semester.copy(periods = unvisited("periods"))
        assertEquals(LocalTime.of(9, 0) to LocalTime.of(10, 0), ScheduleEngine.lessonTimes(term, clock))
        val other = lesson(weekday = 2).copy(weeks = unvisited("weeks"))
        val source = plan(lesson(), other, other.copy(date = "2026-09-08"))
        assertEquals(lesson(), occurrences(source, monday.toString()).single().lesson)
    }

    @Test fun `fixed dates stay on their own day and retain source order with equal recurring times`() {
        val monday = date("2026-09-07")
        val recurring = lesson(weeks = listOf(2, 3)).copy(teacher = "Recurring")
        val fixed = recurring.copy(date = monday.toString(), weekday = 2, weeks = emptyList(), teacher = "Dated")
        for (source in listOf(listOf(fixed, recurring), listOf(recurring, fixed))) {
            val schedule = ScheduleEngine.prepare(semester, plan(*source.toTypedArray()), Settings(), HolidayCalendar())
            assertEquals(source, schedule.occurrences(monday).map { it.lesson })
            assertTrue(schedule.occurrences(monday.plusDays(1)).isEmpty())
            assertEquals(recurring, schedule.occurrences(monday.plusWeeks(1)).single().lesson)
            assertEquals(source, schedule.occurrences(monday).map { it.lesson })
        }
    }

    @Test fun `calendar rules agree between the grid headers and actual classes`() {
        val monday = date("2026-09-07")
        val outside = date("2026-09-01")
        val extra = monday.plusDays(1)
        val saturday = monday.plusDays(12)
        val calendar = HolidayCalendar(days = listOf(
            HolidayDay(outside.toString(), "Outside", statutory = true),
            HolidayDay(monday.toString(), "First", statutory = true),
            HolidayDay(monday.toString(), "Duplicate", workday = true),
            HolidayDay(extra.toString(), "Rest", extraRest = true),
            HolidayDay(saturday.toString(), "Make-up", workday = true, teachingDate = monday.toString()),
            HolidayDay(saturday.minusWeeks(1).toString(), "Workday", workday = true),
        ))
        val term = semester.copy(periods = semester.periods + Period(1, "15:00", "16:00"))
        val source = plan(lesson(), lesson(weekday = 2), lesson(weeks = listOf(3), weekday = 6))
        for (enabled in listOf(false, true)) for (mode in MakeupMode.entries) {
            val settings = Settings(holidaysEnabled = enabled, makeupMode = mode, showOutOfWeek = false)
            val schedule = ScheduleEngine.prepare(term, source, settings, calendar)
            val day = schedule.occurrences(monday).single()
            assertEquals(if (enabled) "First" else null, day.holidayName)
            assertEquals(LocalTime.of(8, 0), day.start)
            assertEquals(LocalTime.of(8, 45), day.end)
            for (date in listOf(monday, extra)) {
                val cancelled = enabled && (date == monday || mode != MakeupMode.OFF)
                assertEquals(cancelled, schedule.isHoliday(date))
                assertEquals(cancelled, !schedule.occurrences(date).single().isActual)
            }
            assertEquals(enabled, schedule.isHoliday(outside))
            assertTrue(schedule.occurrences(outside).isEmpty())
            assertTrue(schedule.occurrences(saturday.minusWeeks(1)).isEmpty())

            val makeup = enabled && mode == MakeupMode.ON
            val weekend = schedule.occurrences(saturday).single()
            assertEquals(saturday, weekend.date)
            assertEquals(if (makeup) 1 else 6, weekend.lesson.weekday)
            assertEquals(if (makeup) 2 else 3, weekend.week)
            assertEquals(makeup, OccurrenceStatus.MAKEUP in weekend.statuses)
            assertTrue(weekend.isActual)
        }
    }

    @Test fun `pending lessons never appear even when stale data also specifies time slots`() {
        val monday = date("2026-09-07")
        val pending = lesson().copy(unscheduled = true)
        val source = plan(pending, Lesson(weeks = listOf(2), weekday = 0, unscheduled = true))
        val calendar = HolidayCalendar(days = listOf(
            HolidayDay(monday.toString(), "Holiday", statutory = true),
            HolidayDay("2026-09-12", "Make-up", workday = true, teachingDate = monday.toString()),
        ))
        assertNull(ScheduleEngine.lessonTimes(semester, pending))
        for (ghosts in listOf(false, true)) {
            val settings = Settings(showOutOfWeek = ghosts, makeupMode = MakeupMode.ON)
            val schedule = ScheduleEngine.prepare(semester, source, settings, calendar)
            assertFalse(schedule.actualDaysFrom(monday).any())
            for (day in 0L..14) {
                val occurrences = schedule.occurrences(monday.plusDays(day))
                assertTrue(occurrences.isEmpty())
                assertTrue(displayCourses(occurrences).isEmpty())
            }
        }
    }

    @Test fun `holiday and out of week statuses are retained together`() {
        val calendar = HolidayCalendar(days = listOf(HolidayDay("2026-09-07", "休假", statutory = true)))
        val occurrence = occurrences(plan(lesson(weeks = listOf(1))), "2026-09-07", Settings(), calendar).single()
        assertEquals(setOf(OccurrenceStatus.OUT_OF_WEEK, OccurrenceStatus.HOLIDAY), occurrence.statuses)
        assertFalse(occurrence.isActual)
    }

    @Test fun `prepared makeup query keeps dated lessons on their own date`() {
        val monday = lesson()
        val fixedMonday = monday.copy(date = "2026-09-07", teacher = "Monday only")
        val fixedSaturday = monday.copy(date = "2026-09-19", teacher = "Saturday only")
        val calendar = HolidayCalendar(days = listOf(HolidayDay("2026-09-19", "补课日", workday = true, teachingDate = "2026-09-07")))
        val schedule = ScheduleEngine.prepare(semester, plan(monday, fixedMonday, fixedSaturday), Settings(makeupMode = MakeupMode.ON), calendar)
        val occurrences = schedule.occurrences(date("2026-09-19"))
        assertEquals(listOf(monday, fixedSaturday), occurrences.map { it.lesson })
        assertEquals(listOf(2, 3), occurrences.map { it.week })
        assertEquals(setOf(OccurrenceStatus.MAKEUP), occurrences.first().statuses)
        assertTrue(occurrences.last().statuses.isEmpty())
    }

    @Test fun `prepared schedule skips invalid times and keeps period fallback`() {
        val fallback = lesson().copy(startTime = "invalid", endTime = "08:45:30")
        val invalid = Lesson(weeks = listOf(2), weekday = 1, startTime = "invalid", endTime = "09:30")
        val schedule = ScheduleEngine.prepare(semester, plan(fallback, invalid), Settings(), HolidayCalendar())
        assertEquals(listOf(fallback), schedule.occurrences(date("2026-09-07")).map { it.lesson })
        assertEquals(LocalTime.of(8, 0) to LocalTime.of(8, 45), ScheduleEngine.lessonTimes(semester, fallback))
        assertNull(ScheduleEngine.lessonTimes(semester, invalid))
    }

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
        val conditions = listOf(false, true).flatMap { sunday ->
            listOf(false, true).flatMap { ghosts ->
                MakeupMode.entries.map { Settings(weekStartsSunday = sunday, makeupMode = it, showOutOfWeek = ghosts) }
            }
        }
        for (settings in conditions) {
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

    private fun lesson(weeks: List<Int> = listOf(2), weekday: Int = 1, startPeriod: Int = 1, endPeriod: Int = 1) =
        Lesson(weeks = weeks, weekday = weekday, startPeriod = startPeriod, endPeriod = endPeriod)

    private fun plan(vararg lessons: Lesson) = Plan(id = "plan", semesterId = semester.id, name = "课程表", courses = listOf(Course(id = "course", name = "课程", lessons = lessons.toList())))

    private fun occurrences(plan: Plan, day: String, settings: Settings = Settings(), calendar: HolidayCalendar = HolidayCalendar()) =
        ScheduleEngine.occurrences(semester, plan, date(day), settings, calendar)

    private fun date(value: String): LocalDate = LocalDate.parse(value)
}
