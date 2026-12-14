package cn.crid.next.core

import java.time.LocalDate
import java.time.LocalTime
import org.junit.Assert.*
import org.junit.Test

class DisplayCourseTest {
    private val semester = Semester(id = "semester", name = "Fall", startDate = "2026-09-07", endDate = "2026-09-27", weeks = 3, periods = emptyList())
    private val first = Lesson(weeks = listOf(1), weekday = 1, startTime = "09:00", endTime = "10:00", teacher = "Teacher One", location = "Room One")
    private val second = first.copy(weeks = listOf(2, 3), teacher = "Teacher Two", location = "Room Two")
    private val plan = Plan(semesterId = semester.id, name = "Plan", courses = listOf(
        Course(name = "Math", lessons = listOf(first)),
        Course(name = "Math", lessons = listOf(second)),
    ))

    @Test fun `current teaching details take precedence even during a holiday`() {
        val firstDay = occurrences("2026-09-07")
        val other = firstDay.last().let { it.copy(course = it.course.copy(name = "  ＭＡＴＨ  ")) }
        val holiday = HolidayCalendar(days = listOf(HolidayDay("2026-09-14", "Holiday", statutory = true)))
        val ordinary = displayCourses(listOf(firstDay.first(), other)).single()
        assertTrue(ordinary.isActual)
        assertEquals(first, ordinary.representative.lesson)
        assertEquals(listOf(1, 2, 3), ordinary.weeks)
        val cancelled = displayCourses(occurrences("2026-09-14", holiday)).single()
        assertEquals(second, cancelled.representative.lesson)
        assertEquals(setOf(OccurrenceStatus.HOLIDAY), cancelled.representative.statuses)
        assertFalse(cancelled.isActual)
        assertEquals(listOf(first, second), cancelled.occurrences.map { it.lesson })
    }

    @Test fun `fixed and weekly lessons share the same slot without rewriting their source`() {
        val recurring = occurrences("2026-09-07").first().copy(lesson = first.copy(weeks = listOf(3, 1, 1)))
        val fixed = recurring.copy(lesson = recurring.lesson.copy(date = "2026-09-07", teacher = "Guest"))
        assertEquals(listOf(1), displayCourses(listOf(fixed)).single().weeks)
        val shared = displayCourses(listOf(recurring, fixed)).single()
        assertEquals(listOf(1, 3), shared.weeks)
        assertEquals(listOf(recurring, fixed), shared.occurrences)
        assertEquals(listOf(3, 1, 1), recurring.lesson.weeks)
        val nextDay = recurring.copy(date = recurring.date.plusWeeks(1), week = 2)
        val later = recurring.copy(start = recurring.start.plusHours(2), end = recurring.end.plusHours(2))
        assertEquals(3, displayCourses(listOf(recurring, nextDay, later)).size)
    }

    @Test fun `overlapping weeks keep a stable representative and never extend current times`() {
        val (current, other) = occurrences("2026-09-07")
        val earlier = other.copy(start = current.start.minusMinutes(15), end = current.end.plusMinutes(15))
        val ghost = current.copy(statuses = setOf(OccurrenceStatus.OUT_OF_WEEK))
        for (preferred in listOf(current, ghost)) {
            val items = listOf(preferred, earlier)
            for (order in listOf(items, items.reversed())) {
                val card = displayCourses(order).single()
                assertEquals(preferred, card.representative)
                assertEquals(preferred.isActual, card.isActual)
                assertEquals(items.toSet(), card.occurrences.toSet())
            }
        }
        assertEquals(2, displayCourses(listOf(other, earlier)).size)
    }

    @Test fun `a continuous class preserves both sources across input order and other weeks`() {
        val source = consecutivePeriods()
        val expected = displayCourses(source).single()
        assertEquals(expected, displayCourses(source.reversed()).single())
        assertEquals(source, expected.occurrences)
        assertEquals(source.first().course.lessons, expected.occurrences.map { it.lesson })
        assertEquals(LocalTime.of(15, 10), source.first().end)
        assertEquals(6, source.first().lesson.endPeriod)
        val otherWeek = source.first().copy(
            start = LocalTime.of(13, 0), end = LocalTime.of(17, 0),
            lesson = source.first().lesson.copy(weeks = listOf(2), teacher = "Another teacher"),
            statuses = setOf(OccurrenceStatus.OUT_OF_WEEK),
        )
        val card = displayCourses(source + otherWeek).single()
        assertEquals(LocalTime.of(13, 30), card.representative.start)
        assertEquals(LocalTime.of(16, 15), card.representative.end)
        assertEquals(source + otherWeek, card.occurrences)
        assertEquals(listOf(1, 2), card.weeks)

        // The card spans the break but the highlighted interval must not.
        val day = source.first().date
        val breakStart = source.first().end
        assertTrue(card.isInProgress(day, source.first().start))
        assertFalse(card.isInProgress(day, breakStart))
        assertEquals(source.last(), card.upcoming(day, breakStart))
        assertTrue(card.isInProgress(day, source.last().start))
        assertNull(card.upcoming(day, source.last().start))
        assertFalse(card.isInProgress(day, source.last().end))
        assertNull(card.upcoming(day, source.last().end))
    }

    @Test fun continuousPeriodsKeepDifferentTeachersRoomsWeeksAndStatusesSeparate() {
        val (before, after) = consecutivePeriods()
        val separatePeriod = after.copy(lesson = after.lesson.copy(startPeriod = 8, endPeriod = 8))
        val differentContexts = listOf(
            separatePeriod,
            after.copy(lesson = after.lesson.copy(teacher = "Other teacher")),
            after.copy(lesson = after.lesson.copy(location = "Other room")),
            after.copy(lesson = after.lesson.copy(weeks = listOf(2))),
            after.copy(lesson = after.lesson.copy(note = "Separate lab session")),
            after.copy(statuses = setOf(OccurrenceStatus.HOLIDAY)),
            after.copy(date = after.date.plusDays(1)),
            after.copy(course = after.course.copy(name = "Different course")),
        )
        differentContexts.forEach { other ->
            assertEquals(2, displayCourses(listOf(before, other)).size)
        }

        val clockOnly = listOf(before, after).map { it.copy(lesson = it.lesson.copy(startPeriod = null, endPeriod = null, startTime = it.start.toString(), endTime = it.end.toString())) }
        assertEquals(2, displayCourses(clockOnly).size)
        val otherWeeks = listOf(before, separatePeriod).map { it.copy(statuses = setOf(OccurrenceStatus.OUT_OF_WEEK)) }
        assertEquals(2, displayCourses(otherWeeks).size)
    }

    @Test fun aContinuationUsesTheLastCompatibleCardAndCanContinueAgain() {
        val (before, after) = consecutivePeriods()
        val earlier = before.copy(start = before.start.minusHours(1))
        val final = after.copy(start = after.end.plusMinutes(10), end = after.end.plusHours(1),
            lesson = after.lesson.copy(startPeriod = 8, endPeriod = 8))
        val cards = displayCourses(listOf(final, earlier, after, before))
        assertEquals(2, cards.size)
        assertEquals(listOf(earlier), cards.first().occurrences)
        assertEquals(listOf(before, after, final), cards.last().occurrences)
        assertEquals(8, cards.last().representative.lesson.endPeriod)
    }

    @Test fun anOverlappingLatestCandidateDoesNotHideAnEarlierCompatibleContinuation() {
        val (before, after) = consecutivePeriods()
        val overlapping = before.copy(start = before.start.plusMinutes(5), end = after.start.plusMinutes(5))
        val cards = displayCourses(listOf(before, overlapping, after))
        assertEquals(2, cards.size)
        assertEquals(listOf(before, after), cards.first().occurrences)
        assertEquals(listOf(overlapping), cards.last().occurrences)
    }

    private fun consecutivePeriods(): List<Occurrence> {
        val start = Lesson(weeks = listOf(1), weekday = 1, startPeriod = 5, endPeriod = 6, teacher = "Teacher", location = "Room")
        val end = start.copy(startPeriod = 7, endPeriod = 7)
        val course = Course(name = "Programming", lessons = listOf(start, end))
        val date = LocalDate.parse("2026-09-07")
        return listOf(
            Occurrence(course, start, date, LocalTime.of(13, 30), LocalTime.of(15, 10), 1),
            Occurrence(course, end, date, LocalTime.of(15, 30), LocalTime.of(16, 15), 1),
        )
    }

    private fun occurrences(day: String, calendar: HolidayCalendar = HolidayCalendar()) =
        ScheduleEngine.occurrences(semester, plan, LocalDate.parse(day), Settings(), calendar)
}
