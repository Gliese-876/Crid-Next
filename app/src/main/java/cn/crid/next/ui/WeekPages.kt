package cn.crid.next.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.ReusableContentHost
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.layout.Layout
import androidx.compose.ui.layout.layoutId
import java.time.LocalDate
import kotlinx.coroutines.delay

// A burst of page turns can reuse the layout from two weeks ago. Outside a
// burst keep just the visible week, even for a long semester or a dense grid.
private const val AdjacentWeekRetentionMs = 3_000L

@Composable
internal fun WeekPages(first: LocalDate, content: @Composable (LocalDate) -> Unit) {
    val pages = remember { mutableStateListOf<LocalDate?>(first, null) }
    var current by remember { mutableIntStateOf(0) }
    var direction by remember { mutableIntStateOf(0) }
    val offset = remember { Animatable(0f) }

    LaunchedEffect(first) {
        val previous = requireNotNull(pages[current])
        if (first != previous) {
            val nextDirection = if (first > previous) 1 else -1
            if (direction != nextDirection) {
                // A reversal exchanges the two pages without resetting their screen positions.
                val start = if (direction == 0) nextDirection.toFloat() else offset.value - direction
                offset.snapTo(start)
                current = 1 - current
                direction = nextDirection
            }
            pages[current] = first
        }
        if (direction != 0) {
            offset.animateTo(0f, AppMotion.pageSpring(.0005f))
            direction = 0
        }
        if (pages[1 - current] != null) {
            delay(AdjacentWeekRetentionMs)
            pages[1 - current] = null
        }
    }

    val active = current
    val move = direction
    Layout(
        modifier = Modifier.fillMaxSize().clipToBounds(),
        content = {
            repeat(2) { slot ->
                val week = pages[slot] ?: return@repeat
                key(slot) {
                    ReusableContentHost(active = active == slot || move != 0) {
                        Box(Modifier.layoutId(slot)) { content(week) }
                    }
                }
            }
        },
    ) { measurables, constraints ->
        val incoming = measurables.first { it.layoutId == active }.measure(constraints)
        // An unplaced slot cannot receive touch, focus or accessibility actions.
        val outgoing = if (move == 0) null else measurables.first { it.layoutId != active }.measure(constraints)
        layout(constraints.maxWidth, constraints.maxHeight) {
            outgoing?.placeWithLayer(0, 0) {
                translationX = (offset.value - move) * size.width
                compositingStrategy = CompositingStrategy.Offscreen
            }
            incoming.placeWithLayer(0, 0) {
                translationX = offset.value * size.width
                compositingStrategy = if (move == 0) CompositingStrategy.Auto else CompositingStrategy.Offscreen
            }
        }
    }
}
