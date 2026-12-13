package cn.crid.next.platform

import cn.crid.next.platform.ReminderScheduler.Registration
import java.time.Instant
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ReminderRegistrationTest {
    @Test fun rejectedAlarmClockCanStillUseAnOrdinaryExactReminder() {
        val attempts = mutableListOf<Registration>()
        val result = ReminderScheduler.registerWithFallback(alarmClock = true, exactAllowed = true) {
            attempts.add(it)
            if (it == Registration.ALARM_CLOCK) throw IllegalStateException()
        }
        assertEquals(listOf(Registration.ALARM_CLOCK, Registration.EXACT), attempts)
        assertEquals(Registration.EXACT, result)
    }

    @Test fun inexactFallbackDoesNotRequireSpecialAccessOrRequestAClock() {
        val attempts = mutableListOf<Registration>()
        val result = ReminderScheduler.registerWithFallback(alarmClock = true, exactAllowed = false) {
            attempts.add(it)
        }
        assertEquals(listOf(Registration.INEXACT), attempts)
        assertEquals(Registration.INEXACT, result)
        assertEquals(Registration.INEXACT, ReminderScheduler.registerWithFallback(false, true) {
            if (it == Registration.EXACT) throw SecurityException()
        })
    }

    @Test fun rejectedTimesStayEligibleForRecoveryWithoutClaimingSuccess() {
        assertEquals(Registration.FAILED, ReminderScheduler.registerWithFallback(true, true) {
            throw IllegalStateException()
        })
        val due = Instant.parse("2026-10-12T07:45:00Z")
        val next = ReminderScheduler.Status(due.toEpochMilli(), Registration.EXACT, null)
        assertEquals(due.plusSeconds(60), next.recheckAt())
        assertEquals(due, next.copy(firstFailure = due.toEpochMilli()).recheckAt())
        assertNull(ReminderScheduler.Status(null, null, null).recheckAt())
    }
}
