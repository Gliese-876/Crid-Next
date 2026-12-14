package cn.crid.next.ui

import androidx.compose.animation.core.animate
import androidx.compose.animation.core.spring
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.awaitHorizontalTouchSlopOrCancellation
import androidx.compose.foundation.gestures.horizontalDrag
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.ReusableContentHost
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.layoutId
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.core.view.HapticFeedbackConstantsCompat
import androidx.core.view.ViewCompat
import java.time.LocalDate
import kotlin.math.abs
import kotlin.math.exp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

// The next turn can reuse a deactivated slot. One settled week stays interactive.
private const val RetentionMs = 3_000L

@Composable
internal fun rememberWeekMotion(first: LocalDate): WeekMotion {
    val scope = rememberCoroutineScope()
    val motion = remember(scope) { WeekMotion(first, scope) }
    val enabled = LocalMotionEnabled.current
    LaunchedEffect(first, enabled) { motion.navigate(first, enabled) }
    return motion
}

/** Positions are measured in viewport widths, velocities in widths per second.
 * Swapping the two slots changes the origin without moving either visible page.
 * The drag can interrupt an arrow, a return to today or a previous release. */
@Stable
internal class WeekMotion(initial: LocalDate, private val scope: CoroutineScope) {
    private val pages = mutableStateListOf<LocalDate?>(initial, null)
    var active by mutableIntStateOf(0)
        private set
    var neighbor by mutableIntStateOf(0)
        private set
    var offset by mutableFloatStateOf(0f)
        private set
    private var moving: Job? = null
    private var contact: Any? = null
    private var finger = 0f
    private val current get() = requireNotNull(pages[active])

    fun page(slot: Int) = pages[slot]

    fun navigate(first: LocalDate, enabled: Boolean) {
        if (!enabled) {
            contact = null
            moving?.cancel()
            neighbor = 0
            offset = 0f
            pages[active] = first
            pages[1 - active] = null
        } else if (current != first) {
            contact = null
            select(first, 0f)
        }
    }

    fun begin(token: Any) {
        moving?.cancel()
        finger = offset
        contact = token
    }

    fun drag(token: Any, delta: Float, limit: Float) {
        if (contact !== token || delta == 0f) return
        val next = finger + delta
        val direction = if (next < 0) 1 else -1
        if (neighbor != direction) {
            pages[1 - active] = current.plusWeeks(direction.toLong())
            neighbor = direction
        }
        // Keep only displayed displacement. Reversing at an edge responds immediately.
        finger = if (abs(next) <= 1) next else {
            val extra = (abs(next) - 1f).coerceAtMost(limit)
            -direction * (1f + extra * .45f)
        }
        if (moving?.isActive == true) return
        // Input can arrive faster or slower than display frames. Sample the
        // latest position on vsync and stop as soon as the finger rests.
        moving = scope.launch {
            var previous = 0L
            while (contact === token && offset != finger) {
                withFrameNanos { stamp ->
                    // A 10 ms time constant smooths input batches independently
                    // of screen frequency. Snap after an interruption or at rest.
                    val elapsedMs = if (previous == 0L) 12f else (stamp - previous) / 1_000_000f
                    previous = stamp
                    val gap = finger - offset
                    offset = if (abs(gap) < .0005f || elapsedMs > 50f) finger
                        else finger - gap * exp(-elapsedMs / 10f)
                }
            }
        }
    }

    fun release(token: Any, direction: Int, velocity: Float): Boolean {
        if (contact !== token) return false
        contact = null
        val target = current.plusWeeks(direction.toLong())
        select(target, velocity.coerceIn(-4f, 4f))
        return true
    }

    private fun select(target: LocalDate, velocity: Float) {
        moving?.cancel()
        if (current != target) {
            val side = if (target > current) 1 else -1
            // Repeated arrows in the same direction replace the arriving content.
            // A reversal reuses the departing slot at its presentation position.
            if (side != -neighbor) {
                active = 1 - active
                offset += side
                neighbor = -side
            }
            pages[active] = target
        }
        if (neighbor == 0) return
        val start = offset
        moving = scope.launch {
            if (start != 0f) {
                val pulledPastEdge = start * neighbor > 0f
                val spec = if (pulledPastEdge) spring(dampingRatio = .76f, stiffness = 520f,
                    visibilityThreshold = .0005f) else AppMotion.pageSpring(.0005f)
                animate(start, 0f, initialVelocity = velocity, animationSpec = spec) { value, _ ->
                    offset = value.coerceIn(-1.035f, 1.035f)
                }
            }
            offset = 0f
            neighbor = 0
            delay(RetentionMs)
            pages[1 - active] = null
        }
    }
}

/** Only the fixed controls and weekday strip take this gesture. Vertical input
 * stays with the timetable, and the course body can still switch main tabs. */
@Composable
internal fun Modifier.weekSwipe(motion: WeekMotion, onWeek: (Int) -> Unit): Modifier {
    val host = LocalView.current
    val enabled = LocalMotionEnabled.current
    val haptic = LocalButtonHapticsEnabled.current
    val turn by rememberUpdatedState<(Int) -> Unit> { direction ->
        if (haptic) ViewCompat.performHapticFeedback(host, HapticFeedbackConstantsCompat.SEGMENT_TICK)
        onWeek(direction)
    }
    val threshold = with(LocalDensity.current) { 32.dp.toPx() }
    return pointerInput(motion, enabled, threshold) {
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false)
            val width = size.width.toFloat().coerceAtLeast(1f)
            var distance = 0f
            var lastMotion = down.uptimeMillis
            val tracker = if (enabled) VelocityTracker() else null
            val start = awaitHorizontalTouchSlopOrCancellation(down.id) { change, excess ->
                change.consume()
                distance = excess
            } ?: return@awaitEachGesture
            val token = Any()
            if (enabled) {
                motion.begin(token)
                motion.drag(token, distance / width, threshold / width)
                lastMotion = start.uptimeMillis
                tracker?.addPosition(start.uptimeMillis, Offset(distance, 0f))
            }
            try {
                val released = horizontalDrag(start.id) { change ->
                    val dx = change.positionChange().x
                    change.consume()
                    distance += dx
                    if (enabled) {
                        lastMotion = change.uptimeMillis
                        tracker?.addPosition(lastMotion, Offset(distance, 0f))
                        motion.drag(token, dx / width, threshold / width)
                    }
                }
                val direction = when {
                    !released || abs(distance) < threshold -> 0
                    distance < 0 -> 1
                    else -> -1
                }
                // A finger held still before lift-off releases from rest.
                val idle = (currentEvent.changes.firstOrNull()?.uptimeMillis ?: lastMotion) - lastMotion
                val velocity = if (direction == 0 || idle >= 120L) 0f
                    else (tracker?.calculateVelocity()?.x ?: 0f) / width
                val accepted = !enabled || motion.release(token, direction, velocity)
                if (accepted && direction != 0) turn(direction)
            } finally {
                if (enabled) motion.release(token, 0, 0f)
            }
        }
    }
}

@Composable
internal fun WeekPages(first: LocalDate, motion: WeekMotion = rememberWeekMotion(first),
                       content: @Composable (LocalDate) -> Unit) {
    val active = motion.active
    val neighbor = motion.neighbor
    Layout(
        modifier = Modifier.fillMaxSize().clipToBounds(),
        content = {
            repeat(2) { slot ->
                val week = motion.page(slot) ?: return@repeat
                key(slot) {
                    ReusableContentHost(active = active == slot || neighbor != 0) {
                        val page = Modifier.layoutId(slot)
                        Box(if (slot == active) page else page.semantics { hideFromAccessibility() }) {
                            content(week)
                        }
                    }
                }
            }
        },
    ) { measurables, constraints ->
        val current = measurables.first { it.layoutId == active }.measure(constraints)
        val other = if (neighbor == 0) null else measurables.first { it.layoutId != active }.measure(constraints)
        layout(constraints.maxWidth, constraints.maxHeight) {
            other?.placeWithLayer(0, 0) {
                translationX = (motion.offset + neighbor) * size.width
                compositingStrategy = CompositingStrategy.Offscreen
            }
            current.placeWithLayer(0, 0) {
                translationX = motion.offset * size.width
                compositingStrategy = if (neighbor == 0) CompositingStrategy.Auto else CompositingStrategy.Offscreen
            }
        }
    }
}
