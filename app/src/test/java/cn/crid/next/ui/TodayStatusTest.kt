package cn.crid.next.ui

import cn.crid.next.core.*
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate
import java.time.LocalTime

class TodayStatusTest {
    private val date = LocalDate.of(2026, 9, 28)

    @Test fun startsJustAheadRoundUpAndUpcomingExamsComeFirst() {
        val course = item("08:00", "10:00")
        val exam = course.copy(course = course.course.copy(id = "exam", isExam = true))
        val agenda = DayAgenda(date, listOf(course, exam))
        val start = course.start
        val justBefore = agenda.status(date, start.minusNanos(1))
        assertEquals(1L, justBefore.minutesToNext)
        assertEquals(2L, agenda.status(date, start.minusMinutes(1).minusNanos(1)).minutesToNext)
        assertEquals(listOf(exam, course), justBefore.next)
        val during = agenda.status(date, start)
        assertEquals(1, during.examCount)
        assertEquals(listOf(exam, course), during.current)
    }

    @Test fun nextDayIsLoadedOnceAfterTheLastStartAndFiltersCancelledClasses() {
        val last = item("09:00", "10:00")
        val future = item("09:00", "10:00", "Seminar", date.plusDays(1))
        val concurrent = item("09:00", "10:30", "Lab", future.date)
        val cancelled = item("08:00", "10:00", "Cancelled", future.date).copy(statuses = setOf(OccurrenceStatus.HOLIDAY))
        var calls = 0
        val agenda = DayAgenda(date, listOf(last)) {
            calls++
            listOf(cancelled, concurrent, future)
        }

        assertEquals(last, agenda.status(date, LocalTime.of(8, 59)).next.single())
        assertTrue(agenda.status(date.plusDays(1), LocalTime.NOON).next.isEmpty())
        assertEquals(last, agenda.status(date.minusDays(1), LocalTime.NOON).next.single())
        assertEquals(0, calls)
        for (time in listOf(last.start, last.end)) {
            val status = agenda.status(date, time)
            assertEquals(listOf(future, concurrent), status.next)
            assertNull(status.minutesToNext)
        }
        assertEquals(1, calls)
    }

    @Test fun cancelledAndOtherWeekSubstitutionsNeverAdvertiseAMakeup() {
        val makeup = item("08:00", "09:00").copy(statuses = setOf(OccurrenceStatus.MAKEUP))
        assertEquals(EventBadgeKind.MAKEUP, makeup.badge)
        for (reason in listOf(OccurrenceStatus.OUT_OF_WEEK, OccurrenceStatus.HOLIDAY)) {
            val skipped = makeup.copy(statuses = makeup.statuses + reason)
            assertNull(skipped.badge)
            assertTrue(DayAgenda(date, listOf(skipped)).items.isEmpty())
        }
    }

    private fun item(start: String, end: String, name: String = "Class", day: LocalDate = date): Occurrence {
        val lesson = Lesson(date = day.toString(), startTime = start, endTime = end)
        return Occurrence(Course(name = name, lessons = listOf(lesson)), lesson, day,
            LocalTime.parse(start), LocalTime.parse(end), 1)
    }
}
