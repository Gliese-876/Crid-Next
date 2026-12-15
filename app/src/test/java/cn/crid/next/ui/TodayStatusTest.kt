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

    @Test fun finalMeetingIsExclusiveAndTomorrowOnlyAppearsAfterMidnight() {
        val last = item("15:30", "17:10")
        val future = item("08:00", "09:40", "Seminar", date.plusDays(1))
        val cancelled = item("18:00", "20:00").copy(statuses = setOf(OccurrenceStatus.HOLIDAY))
        val all = listOf(last, future, cancelled)
        val agenda = DayAgenda(date, all)
        assertEquals(last, agenda.status(date, last.start.minusNanos(1)).next.single())
        val during = agenda.status(date, last.end.minusNanos(1))
        assertEquals(listOf(last), during.current)
        assertTrue(during.next.isEmpty())
        for (time in listOf(last.end, LocalTime.MAX)) {
            val status = agenda.status(date, time)
            assertEquals(TodayCoursePhase.FINISHED, status.phase)
            assertEquals(listOf(last), agenda.items)
            assertTrue(status.current.isEmpty() && status.next.isEmpty())
            assertNull(status.minutesToNext)
        }
        val tomorrow = DayAgenda(future.date, all).status(future.date, LocalTime.MIDNIGHT)
        assertEquals(TodayCoursePhase.BEFORE_CLASS, tomorrow.phase)
        assertEquals(future, tomorrow.next.single())
        assertEquals(480L, tomorrow.minutesToNext)
        val empty = DayAgenda(date, listOf(future, cancelled)).status(date, LocalTime.NOON)
        assertEquals(TodayCoursePhase.EMPTY, empty.phase)
        assertTrue(empty.next.isEmpty())
    }

    @Test fun aBreakOrOverlappingExamOnlyFinishesWhenTheLastActualMeetingEnds() {
        val morning = item("08:00", "09:00")
        val exam = item("10:00", "12:00").copy(course = morning.course.copy(id = "exam", isExam = true))
        val seminar = item("10:30", "11:00", "Seminar")
        val agenda = DayAgenda(date, listOf(morning, exam, seminar))
        val pause = agenda.status(date, morning.end)
        assertEquals(TodayCoursePhase.BREAK, pause.phase)
        assertEquals(exam, pause.next.single())
        val stillActive = agenda.status(date, seminar.end)
        assertEquals(listOf(exam), stillActive.current)
        assertEquals(TodayCoursePhase.IN_CLASS, stillActive.phase)
        val ended = agenda.status(date, exam.end)
        assertEquals(TodayCoursePhase.FINISHED, ended.phase)
        assertEquals(1, ended.examCount)
        assertEquals("今日安排已结束", ended.title(UiText(Language.ZH_CN)))
        assertEquals("今日安排已結束", ended.title(UiText(Language.ZH_TW)))
        assertEquals("Today’s events have ended", ended.title(UiText(Language.EN)))
    }

    @Test fun cancelledAndOtherWeekSubstitutionsNeverAdvertiseAMakeup() {
        val makeup = item("08:00", "09:00").copy(statuses = setOf(OccurrenceStatus.MAKEUP))
        assertEquals(EventMark.MAKEUP, makeup.mark)
        for (reason in listOf(OccurrenceStatus.OUT_OF_WEEK, OccurrenceStatus.HOLIDAY)) {
            val skipped = makeup.copy(statuses = makeup.statuses + reason)
            assertNull(skipped.mark)
            assertTrue(DayAgenda(date, listOf(skipped)).items.isEmpty())
        }
    }

    private fun item(start: String, end: String, name: String = "Class", day: LocalDate = date): Occurrence {
        val lesson = Lesson(date = day.toString(), startTime = start, endTime = end)
        return Occurrence(Course(name = name, lessons = listOf(lesson)), lesson, day,
            LocalTime.parse(start), LocalTime.parse(end), 1)
    }
}
