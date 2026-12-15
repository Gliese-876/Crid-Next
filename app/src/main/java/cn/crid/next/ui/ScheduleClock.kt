package cn.crid.next.ui

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.State
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.structuralEqualityPolicy
import androidx.compose.ui.platform.LocalContext
import androidx.core.content.ContextCompat
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import cn.crid.next.core.Occurrence
import cn.crid.next.core.PreparedSchedule
import cn.crid.next.core.isInProgress
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.isActive
import kotlinx.coroutines.withTimeoutOrNull
import java.time.Clock
import java.time.Duration
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.ZonedDateTime

internal val LocalScheduleClock = compositionLocalOf<ScheduleClock?> { null }

/** One clock for the visible window and all open sheets. Only countdowns and visible course progress need minute ticks. */
@Stable
internal class ScheduleClock(private val clock: Clock?, val schedule: PreparedSchedule?) : State<LocalDateTime> {
    private fun read() = if (clock == null) ZonedDateTime.now() else ZonedDateTime.now(clock)

    var instant by mutableStateOf(read())
        private set
    override val value: LocalDateTime get() = instant.toLocalDateTime()
    val today by derivedStateOf(structuralEqualityPolicy()) { value.toLocalDate() }
    val occurrences by derivedStateOf { schedule?.occurrences(today).orEmpty() }
    val current by derivedStateOf(structuralEqualityPolicy()) {
        val now = value.toLocalTime()
        occurrences.filter { it.isInProgress(today, now) }
    }

    /** Wall time can skip or repeat during a zone transition. Recheck at that boundary too. */
    fun refresh(countdown: Boolean, preview: LocalDate?): Long {
        val stamp = read()
        instant = stamp
        val time = stamp.toLocalTime()
        val events = occurrences
        if (current.isNotEmpty() || (countdown && (preview == null || preview == today) &&
                events.any { it.isActual && it.start > time })) {
            return 60_000L - time.second * 1_000L - time.nano / 1_000_000L
        }
        var boundary: LocalTime? = null
        for (event in events) {
            if (!event.isActual || event.end <= time) continue
            val change = if (event.start > time) event.start else event.end
            if (boundary == null || change < boundary) boundary = change
        }
        var next = (boundary?.let { stamp.with(it) } ?: today.plusDays(1).atStartOfDay(stamp.zone)).toInstant()
        val start = stamp.toInstant()
        stamp.zone.rules.nextTransition(start)?.let { next = minOf(next, it.instant) }
        return (Duration.between(start, next).toMillis() + 1).coerceAtLeast(1L)
    }
}

@Composable
internal fun rememberScheduleClock(
    clock: Clock? = null, schedule: PreparedSchedule? = null, countdown: Boolean = false, preview: LocalDate? = null,
): ScheduleClock {
    val lifecycle = LocalLifecycleOwner.current.lifecycle
    val context = LocalContext.current.applicationContext
    val reading = remember(clock, schedule) { ScheduleClock(clock, schedule) }
    LaunchedEffect(lifecycle, context, reading, countdown, preview) {
        lifecycle.repeatOnLifecycle(Lifecycle.State.RESUMED) {
            val changed = Channel<Unit>(Channel.CONFLATED)
            val receiver = object : BroadcastReceiver() {
                override fun onReceive(context: Context, intent: Intent) { changed.trySend(Unit) }
            }
            val filter = IntentFilter().apply {
                addAction(Intent.ACTION_TIME_CHANGED)
                addAction(Intent.ACTION_TIMEZONE_CHANGED)
                addAction(Intent.ACTION_DATE_CHANGED)
            }
            ContextCompat.registerReceiver(context, receiver, filter, ContextCompat.RECEIVER_NOT_EXPORTED)
            try {
                while (isActive) {
                    withTimeoutOrNull(reading.refresh(countdown, preview)) { changed.receive() }
                }
            } finally {
                context.unregisterReceiver(receiver)
            }
        }
    }
    return reading
}

/** Match the original meeting, including its date. A merged card can span several such meetings. */
internal fun List<Occurrence>.includes(item: Occurrence): Boolean =
    item.isActual && any { it.date == item.date && it.course.id == item.course.id && it.lesson == item.lesson }
