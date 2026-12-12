package cn.crid.next.ui

import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.ui.ExperimentalComposeUiApi
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.unit.IntSize
import kotlin.math.abs

/** Hit the actual rendered choices, including unequal widths, gaps and wrapped rows. */
internal class GlassChoiceBounds {
    private var group: LayoutCoordinates? = null
    private val items = mutableMapOf<Int, LayoutCoordinates>()

    fun group(modifier: Modifier) = modifier.onGloballyPositioned { group = it }
    fun item(modifier: Modifier, index: Int) = modifier.onGloballyPositioned { items[index] = it }

    fun rects(count: Int): List<Rect> {
        val parent = group
        return List(count) { index ->
            val child = items[index]
            if (parent?.isAttached == true && child?.isAttached == true) parent.localBoundingBoxOf(child)
            else Rect.Zero
        }
    }
}

/** Intersections along the pointer path, including slots skipped between two input samples. */
internal class GlassChoiceContacts(private val bounds: List<Rect>, down: Offset, initial: Int) {
    private var previous = down
    var active = initial
        private set

    fun move(to: Offset, tick: () -> Unit) {
        if (to == previous) return
        val end = bounds.indexOfFirst { it.contains(to) }
        if (end < 0 || end != active) {
            val entries = bounds.mapIndexedNotNull { i, rect -> entry(rect, previous, to)?.let { it to i } }
            for ((_, i) in entries.sortedBy { it.first }) {
                if (active != i) tick()
                active = i
            }
            if (end >= 0 && active != end) tick()
        }
        previous = to
        active = end
    }

    private fun entry(bounds: Rect, from: Offset, to: Offset): Float? {
        if (bounds.isEmpty) return null
        var first = 0f
        var last = 1f
        fun clip(a: Float, b: Float, low: Float, high: Float): Boolean {
            if (a == b) return a >= low && a < high
            val t0 = (low - a) / (b - a)
            val t1 = (high - a) / (b - a)
            first = maxOf(first, minOf(t0, t1))
            last = minOf(last, maxOf(t0, t1))
            return first < last
        }
        return if (clip(from.x, to.x, bounds.left, bounds.right) &&
            clip(from.y, to.y, bounds.top, bounds.bottom)) first else null
    }
}

/** Children own taps and accessibility actions. Only an accepted drag takes over selection. */
@Composable
@OptIn(ExperimentalComposeUiApi::class)
internal fun Modifier.scrubGlassChoices(
    choicesKey: Any,
    bounds: (IntSize) -> List<Rect>,
    orientation: Orientation = Orientation.Horizontal,
    onPress: (Int) -> Unit = {},
    onDrag: (Offset, IntSize, Int) -> Unit = { _, _, _ -> },
    onEnd: () -> Unit = {},
    onCommit: (Int) -> Unit,
): Modifier {
    val targets by rememberUpdatedState(bounds)
    val press by rememberUpdatedState(onPress)
    val drag by rememberUpdatedState(onDrag)
    val end by rememberUpdatedState(onEnd)
    val commit by rememberUpdatedState(onCommit)
    val tick by rememberUpdatedState(rememberGlassSelectionTick())
    return pointerInput(choicesKey, orientation) {
        awaitEachGesture {
            val down = awaitFirstDown(pass = PointerEventPass.Initial)
            val rects = targets(size)
            val start = rects.indexOfFirst { it.contains(down.position) }
            if (start < 0 || currentEvent.changes.size != 1) return@awaitEachGesture
            val contacts = GlassChoiceContacts(rects, down.position, start)
            val fingerTick = tick
            var captured = false
            press(start)
            try {
                while (true) {
                    val event = awaitPointerEvent(PointerEventPass.Initial)
                    if (event.changes.size != 1) {
                        event.changes.forEach { it.consume() }
                        break
                    }
                    val change = event.changes.single()
                    if (change.id != down.id || change.isConsumed) break
                    if (!captured) {
                        val delta = change.position - down.position
                        val horizontal = orientation == Orientation.Horizontal
                        val along = abs(if (horizontal) delta.x else delta.y)
                        val across = abs(if (horizontal) delta.y else delta.x)
                        if (across > viewConfiguration.touchSlop && across > along) break
                        captured = along > viewConfiguration.touchSlop
                    }
                    if (captured) {
                        change.historical.forEach { contacts.move(it.position, fingerTick) }
                        contacts.move(change.position, fingerTick)
                        change.consume()
                        drag(change.position, size, contacts.active)
                    }
                    if (!change.pressed) {
                        if (captured && contacts.active >= 0) commit(contacts.active)
                        break
                    }
                }
            } finally {
                end()
            }
        }
    }
}
