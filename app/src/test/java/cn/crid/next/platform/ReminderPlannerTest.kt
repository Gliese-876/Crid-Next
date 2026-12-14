package cn.crid.next.platform

import cn.crid.next.core.*
import cn.crid.next.platform.ReminderScheduler.Registration
import cn.crid.next.platform.ReminderScheduler.Registration.*
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import org.junit.Assert.*
import org.junit.Test
import java.time.Instant
import java.time.LocalTime
import java.time.ZoneId

class ReminderPlannerTest {
    private val zone = ZoneId.of("Asia/Shanghai")
    private val semester = Semester("s", "Fall", "2026-10-12", "2026-10-31", 3,
        listOf(Period(1, "08:00", "08:45")))
    private val lesson = Lesson(weeks = listOf(1, 2, 3), weekday = 1, startPeriod = 1, endPeriod = 1)
    private val plan = Plan("p", "s", "Plan", listOf(Course("c", "Class", lessons = listOf(lesson))))
    private val state = AppState(listOf(semester), listOf(plan), "s", "p", Settings(remindersEnabled = true))
    private val calendar = HolidayCalendar()
    private val before = Instant.parse("2026-10-11T23:00:00Z") // Monday 07:00 local
    private val due = Instant.parse("2026-10-11T23:45:00Z").toEpochMilli()

    @Test fun rejectedAlarmsFallBackOnlyAsFarAsNeededAndRemainRetryable() {
        fun checkFallback(clock: Boolean, exact: Boolean, succeeds: Registration, vararg expected: Registration) {
            val attempts = mutableListOf<Registration>()
            val result = ReminderScheduler.registerWithFallback(clock, exact) { mode ->
                attempts += mode
                if (mode != succeeds) {
                    if (mode == ALARM_CLOCK) throw IllegalStateException()
                    throw SecurityException()
                }
            }
            assertEquals(expected.toList(), attempts)
            assertEquals(succeeds, result)
        }
        checkFallback(clock = true, exact = true, EXACT, ALARM_CLOCK, EXACT)
        checkFallback(clock = true, exact = false, INEXACT, INEXACT)
        checkFallback(clock = false, exact = true, INEXACT, EXACT, INEXACT)
        checkFallback(clock = true, exact = true, FAILED, ALARM_CLOCK, EXACT, INEXACT)
        val next = ReminderScheduler.Status(due, EXACT, null)
        val instant = Instant.ofEpochMilli(due)
        assertEquals(instant.plusSeconds(60), next.recheckAt())
        assertEquals(instant, next.copy(firstFailure = due).recheckAt())
        assertNull(ReminderScheduler.Status(null, null, null).recheckAt())
    }

    @Test fun oldNoticesCannotFireAfterDisablingChangingOrCancellingALesson() {
        val trigger = Instant.ofEpochMilli(due)
        val disabled = state.copy(settings = state.settings.copy(remindersEnabled = false))
        val edited = state.copy(settings = state.settings.copy(reminderMinutes = 5))
        val otherWeek = plan.courses.single().copy(lessons = listOf(lesson.copy(weeks = listOf(2))))
        val moved = state.copy(plans = listOf(plan.copy(courses = listOf(otherWeek))))
        val holiday = HolidayCalendar(days = listOf(HolidayDay("2026-10-12", "Rest", statutory = true)))
        for ((app, days) in listOf(disabled to calendar, edited to calendar, moved to calendar,
            state.copy(plans = emptyList()) to calendar, state to holiday)) {
            assertTrue(ReminderPlanner.dueOccurrences(app, days, due, trigger, zone).isEmpty())
            assertTrue(ReminderSnapshot.create(app, days, before, zone).notices.none { it.due(zone) == due })
        }
    }

    @Test fun theLiveScheduleAndRestoredSnapshotAgreeOnTheLateDeliveryWindow() {
        val snapshot = ReminderSnapshot.create(state, calendar, before, zone)
        val restored = Json.decodeFromString<ReminderSnapshot>(Json.encodeToString(snapshot))
        val notice = restored.notices.first()
        val trigger = Instant.ofEpochMilli(due)
        val cases = listOf(trigger.minusMillis(1) to false, trigger to true,
            trigger.plusSeconds(20 * 60) to true, notice.end(zone) to false)
        for ((time, eligible) in cases) {
            val live = ReminderPlanner.dueOccurrences(state, calendar, due, time, zone)
            assertEquals(time.toString(), eligible, live.isNotEmpty())
            assertEquals(time.toString(), eligible, notice.isDue(due, time, zone))
        }
        assertFalse(notice in restored.remaining(before, zone, setOf(notice.id)))
        assertFalse(notice in restored.remaining(notice.end(zone), zone, emptySet()))
    }

    @Test fun lessonAfterMidnightCanBeAnnouncedPreviousDay() {
        val midnight = lesson.copy(weekday = 2, startPeriod = null, endPeriod = null, startTime = "00:05", endTime = "00:50")
        val nextDay = state.copy(plans = listOf(plan.copy(courses = listOf(plan.courses.single().copy(lessons = listOf(midnight))))))
        val expected = Instant.parse("2026-10-12T15:50:00Z").toEpochMilli()
        assertEquals(expected, ReminderPlanner.nextDue(nextDay, calendar, Instant.parse("2026-10-12T15:40:00Z"), zone))
        assertEquals(1, ReminderPlanner.dueOccurrences(nextDay, calendar, expected, Instant.ofEpochMilli(expected), zone).size)
    }

    @Test fun stableDeliveryIdentitySurvivesSpacingAndDistinguishesPlanAndRoom() {
        val occurrence = ReminderPlanner.dueOccurrences(state, calendar, due, Instant.ofEpochMilli(due), zone).single()
        val first = occurrence.copy(lesson = occurrence.lesson.copy(location = "励耘楼A203", teacher = "张老师A"))
        val formatted = occurrence.copy(lesson = occurrence.lesson.copy(location = "励耘楼 A203", teacher = "张老师 A"))
        assertEquals("2026-10-12:34945334055aaa4f72dc714eafd591779c60102b23c40d8ce46bf930226818be",
            ReminderIdentity.deliveryId(state, first))
        assertEquals(ReminderIdentity.deliveryId(state, first), ReminderIdentity.deliveryId(state, formatted))
        assertNotEquals(ReminderIdentity.deliveryId(state, first),
            ReminderIdentity.deliveryId(state.copy(selectedPlanId = "other"), first))
        assertNotEquals(ReminderIdentity.deliveryId(state, first),
            ReminderIdentity.deliveryId(state, first.copy(lesson = first.lesson.copy(location = "B203"))))
    }

    @Test fun examIdentitySurvivesReimportAndDoesNotSuppressAClassAtTheSameTime() {
        val occurrence = ReminderPlanner.dueOccurrences(state, calendar, due, Instant.ofEpochMilli(due), zone).single()
        val exam = occurrence.copy(course = occurrence.course.copy(isExam = true))
        val reimport = exam.copy(course = exam.course.copy(id = "new-id"))
        assertNotEquals(ReminderIdentity.deliveryId(state, occurrence), ReminderIdentity.deliveryId(state, exam))
        assertEquals(ReminderIdentity.deliveryId(state, exam), ReminderIdentity.deliveryId(state, reimport))
        assertNotEquals(ReminderIdentity.deliveryId(state, exam), ReminderIdentity.deliveryId(state,
            exam.copy(date = exam.date.plusDays(1))))
    }

    @Test fun deliveredClassIdentityDoesNotChangeWithDeviceTimeZone() {
        val tokyo = ZoneId.of("Asia/Tokyo")
        val japanDue = ReminderPlanner.nextDue(state, calendar, before.minusSeconds(3600), tokyo)!!
        assertNotEquals(due, japanDue)
        val inChina = ReminderPlanner.dueOccurrences(state, calendar, due, Instant.ofEpochMilli(due), zone).single()
        val inJapan = ReminderPlanner.dueOccurrences(state, calendar, japanDue, Instant.ofEpochMilli(japanDue), tokyo).single()
        assertEquals(ReminderIdentity.deliveryId(state, inChina), ReminderIdentity.deliveryId(state, inJapan))
    }

    @Test fun sundayWeekStartAndMakeupDatesAreIncludedInCandidateSchedule() {
        val sundayState = state.copy(semesters = listOf(semester.copy(startDate = "2026-10-11")),
            settings = state.settings.copy(weekStartsSunday = true, makeupMode = MakeupMode.ON))
        val holidays = HolidayCalendar(days = listOf(
            HolidayDay("2026-10-12", "Rest", statutory = true),
            HolidayDay("2026-10-17", "Makeup", workday = true, teachingDate = "2026-10-12")))
        val times = ReminderPlanner.upcomingDues(sundayState, holidays, before, zone)
        assertFalse(due in times)
        assertTrue(due + 5L * 86400000 in times)
    }

    @Test(timeout = 2_000) fun sparseLessonsDoNotRequireTraversingTheEntireSemester() {
        val course = plan.courses.single().copy(lessons = listOf(lesson.copy(weeks = listOf(1, 5, 10))))
        val distant = state.copy(semesters = listOf(semester.copy(endDate = "+999999999-12-31")),
            plans = listOf(plan.copy(courses = listOf(course))))
        val expected = listOf(0L, 28L, 63L).map { due + it * 86_400_000 }
        assertEquals(expected, ReminderPlanner.upcomingDues(distant, calendar, before, zone))
    }

    @Test fun boundCountsTriggerTimesAndPreservesEverySimultaneousNoticeWithoutPrivateMetadata() {
        val firstTime = LocalTime.of(8, 0)
        val times = (0L..64L).map { minute ->
            Lesson(date = "2026-10-12", startTime = firstTime.plusMinutes(minute).toString(),
                endTime = firstTime.plusMinutes(minute + 30).toString())
        }
        val regular = Course("first", "Algebra", lessons = times)
        val exam = regular.copy(id = "second", isExam = true)
        val simultaneous = state.copy(plans = listOf(plan.copy(courses = listOf(regular, exam))),
            settings = state.settings.copy(reminderAlarmClock = true, language = Language.EN))
        val snapshot = ReminderSnapshot.create(simultaneous, calendar, before, zone)
        val encoded = Json.encodeToString(snapshot)
        listOf("selectedPlanId", "semesters", "plans", "credits", "apiKey", "password").forEach {
            assertFalse(encoded.contains(it))
        }
        val restored = Json.decodeFromString<ReminderSnapshot>(encoded)
        assertEquals(snapshot, restored)
        assertTrue(restored.alarmClock)
        assertEquals(Language.EN, restored.language)
        val notices = restored.notices
        assertEquals(128, notices.size)
        assertEquals(128, notices.map { it.id }.distinct().size)
        assertEquals(64, notices.map { it.due(zone) }.distinct().size)
        assertEquals(setOf(false, true), notices.takeLast(2).map { it.isExam }.toSet())
        assertEquals(2, notices.count { it.startLocal == "2026-10-12T09:03" })
        assertFalse(notices.any { it.startLocal == "2026-10-12T09:04" })
    }

    @Test fun springClockGapDoesNotKeepAClassThatEndsBeforeItsResolvedReminder() {
        val springSemester = semester.copy(startDate = "2026-03-02", endDate = "2026-03-15", weeks = 2)
        val gap = Lesson(date = "2026-03-08", weekday = 7, startTime = "02:45", endTime = "03:00")
        val springState = state.copy(semesters = listOf(springSemester),
            plans = listOf(plan.copy(courses = listOf(Course(name = "Overnight", lessons = listOf(gap))))),
            settings = state.settings.copy(reminderMinutes = 0))
        assertTrue(ReminderSnapshot.create(springState, HolidayCalendar(), Instant.parse("2026-03-08T05:00:00Z"),
            ZoneId.of("America/New_York")).notices.isEmpty())
    }

    @Test fun timezoneChangeRecomputesLocalClassAndElapsedLeadAcrossDstAndMidnight() {
        val notice = ReminderNotice("stable", 120, "2026-03-08T03:30", "2026-03-08T04:30", "Class", "Room")
        val newYork = ZoneId.of("America/New_York")
        assertEquals(Instant.parse("2026-03-08T05:30:00Z").toEpochMilli(), notice.due(newYork))
        assertEquals(Instant.parse("2026-03-07T17:30:00Z").toEpochMilli(), notice.due(zone))
        val midnight = notice.copy(startLocal = "2026-10-12T00:05", endLocal = "2026-10-12T00:50", advanceMinutes = 15)
        assertEquals("2026-10-11T23:50", Instant.ofEpochMilli(midnight.due(zone)).atZone(zone).toLocalDateTime().toString())
    }

    @Test fun oldRecordsRemainOrdinaryReminders() {
        val legacy = """{"id":"old","advanceMinutes":0,"startLocal":"2026-09-01T08:00","endLocal":"2026-09-01T09:00","title":"Class","details":"A"}"""
        val notice = Json.decodeFromString<ReminderNotice>(legacy)
        assertFalse(notice.isExam || notice.isMakeup)
        val settings = Json.decodeFromString<Settings>("""{"remindersEnabled":true,"reminderMinutes":10}""")
        assertTrue(settings.remindersEnabled)
        assertFalse(settings.reminderAlarmClock)
    }
}
