package cn.crid.next.ui

import androidx.compose.animation.core.animate
import androidx.compose.animation.core.spring
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.systemGestures
import androidx.compose.foundation.pager.PagerState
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
import androidx.compose.ui.input.pointer.changedToUp
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInWindow
import androidx.compose.ui.platform.LocalLayoutDirection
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
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.channels.Channel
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

// Drive the native pager only once a page drag is intentional. Absolute targets
// let a slow frame skip queued moves without losing any of the displacement.
private class PageDrag(scope: CoroutineScope, pager: PagerState, settle: (Int) -> Unit) {
    private val targets = Channel<Float>(Channel.CONFLATED)
    private var destination = 0

    init {
        scope.launch(start = CoroutineStart.UNDISPATCHED) {
            pager.scroll {
                var consumed = 0f
                for (target in targets) consumed += scrollBy(target - consumed)
            }
            settle(destination)
        }
    }

    fun move(distance: Float) { targets.trySend(distance) }

    fun finish(direction: Int) {
        destination = direction
        targets.close()
    }
}

private class WeekBounds { var windowX = 0f }

/** A single recognizer covers the title, week controls, dates and lessons.
 * Do not nominate the app for system back gestures, even on three-button devices. */
@Composable
internal fun Modifier.weekSwipe(
    motion: WeekMotion, pager: PagerState, page: Int,
    onWeek: (Int) -> Unit, onPage: (Int) -> Unit,
): Modifier {
    val host = LocalView.current
    val enabled = LocalMotionEnabled.current
    val haptic = LocalButtonHapticsEnabled.current
    val scope = rememberCoroutineScope()
    val pageTurn by rememberUpdatedState(onPage)
    val turn by rememberUpdatedState<(Int) -> Unit> { direction ->
        if (haptic) ViewCompat.performHapticFeedback(host, HapticFeedbackConstantsCompat.SEGMENT_TICK)
        onWeek(direction)
    }
    val bounds = remember { WeekBounds() }
    val density = LocalDensity.current
    val layout = LocalLayoutDirection.current
    val insets = WindowInsets.systemGestures
    val minimum = with(density) { 32.dp.toPx() }
    return onGloballyPositioned { bounds.windowX = it.positionInWindow().x }
        .pointerInput(motion, pager, enabled, minimum, layout, insets) {
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = false)
                if (pager.settledPage != page || pager.isScrollInProgress) return@awaitEachGesture
                val left = maxOf(minimum / 2, insets.getLeft(density, layout).toFloat())
                val right = host.width - maxOf(minimum / 2, insets.getRight(density, layout).toFloat())
                if (down.position.x + bounds.windowX !in left..right) return@awaitEachGesture
                val width = size.width.toFloat().coerceAtLeast(1f)
                val longDrag = width * .56f
                val token = Any()
                val tracker = if (enabled) VelocityTracker() else null
                var lastMotion = down.uptimeMillis
                var horizontal = false
                var preview = false
                var pageDrag: PageDrag? = null
                var pageMode = false
                var two = false
                var firstTravel = 0f
                var secondTravel = 0f
                var distance = 0f
                var pageDirection = 0
                try {
                    while (true) {
                        val event = awaitPointerEvent()
                        val changes = event.changes
                        if (changes.any { it.isConsumed } || changes.size > 2) break
                        if (changes.none { it.pressed }) {
                            if (!horizontal || !changes.all { it.changedToUp() }) break
                            val direction = when {
                                abs(distance) < minimum -> 0
                                distance < 0 -> 1
                                else -> -1
                            }
                            if (pageMode || two) {
                                // Pulling a long drag back cancels it instead of changing a week.
                                if (two || abs(distance) >= longDrag) pageDirection = direction
                                if (pageDrag == null && pageDirection != 0) pageTurn(pageDirection)
                            } else {
                                val idle = changes.first().uptimeMillis - lastMotion
                                val velocity = if (direction == 0 || idle >= 120L) 0f
                                    else (tracker?.calculateVelocity()?.x ?: 0f) / width
                                val accepted = !enabled || motion.release(token, direction, velocity)
                                if (accepted && direction != 0) turn(direction)
                            }
                            break
                        }
                        val primary = changes.firstOrNull { it.id == down.id }
                        if (changes.size == 2 && !two) {
                            if (changes.any { it.position.x + bounds.windowX !in left..right }) break
                            two = true
                            distance = 0f
                            if (preview) motion.release(token, 0, 0f)
                        }
                        if (two && (changes.size < 2 || !changes.all { it.pressed })) {
                            // A remaining finger cannot turn the same gesture into another action.
                            if (horizontal) changes.forEach { it.consume() }
                            continue
                        }
                        if (primary == null) break
                        val delta = primary.position - down.position
                        if (!horizontal) {
                            if (abs(delta.y) > viewConfiguration.touchSlop && abs(delta.y) >= abs(delta.x)) break
                            if (abs(delta.x) < viewConfiguration.touchSlop || abs(delta.x) < abs(delta.y) * 1.35f) continue
                            horizontal = true
                        }
                        changes.forEach { it.consume() }
                        val previous = distance
                        if (two) {
                            val other = changes.first { it.id != down.id }
                            firstTravel += primary.position.x - primary.previousPosition.x
                            secondTravel += other.position.x - other.previousPosition.x
                            // Only the common translation counts. A pinch or a resting second finger cannot page.
                            distance = when {
                                firstTravel > 0 && secondTravel > 0 -> minOf(firstTravel, secondTravel)
                                firstTravel < 0 && secondTravel < 0 -> maxOf(firstTravel, secondTravel)
                                else -> 0f
                            }
                        } else distance = delta.x
                        if (two || abs(distance) >= longDrag) pageMode = true
                        if (pageMode) {
                            if (preview) {
                                motion.release(token, 0, 0f)
                                preview = false
                            }
                            if (enabled && (pageDrag != null || abs(distance) >= viewConfiguration.touchSlop)) {
                                val drag = pageDrag ?: PageDrag(scope, pager) { pageTurn(it) }.also { pageDrag = it }
                                val travel = if (two) distance else (abs(distance) - longDrag).coerceAtLeast(0f) *
                                    if (distance < 0) -1f else 1f
                                drag.move(-travel.coerceIn(-width * .82f, width * .82f))
                            }
                        } else if (enabled) {
                            if (!preview) { motion.begin(token); preview = true }
                            lastMotion = primary.uptimeMillis
                            tracker?.addPosition(lastMotion, Offset(distance, 0f))
                            motion.drag(token, (distance - previous) / width, minimum / width)
                        }
                    }
                } finally {
                    if (preview) motion.release(token, 0, 0f)
                    pageDrag?.finish(pageDirection)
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
            // During a turn reuse the two rasterized pages across frames. Release the buffer at rest.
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
