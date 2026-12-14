package cn.crid.next.ui

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.semantics.SemanticsProperties
import cn.crid.next.MainActivity
import cn.crid.next.core.Language
import cn.crid.next.data.AppRepository
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import java.util.Locale
import kotlin.math.abs

class GlassTabTapInstrumentedTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()
    private val routes = listOf("today", "week", "plans", "settings")

    @Test fun actualNearFarAndInterruptedTapsKeepTravellingFromTheVisibleCapsule() {
        val repository = AppRepository.get(compose.activity)
        val old = repository.state.value.settings
        try {
            runBlocking { repository.update { it.copy(settings = old.copy(language = Language.EN, liquidGlassEnabled = true)) } }
            fun tap(route: String) = compose.onNodeWithTag("nav_$route").performTouchInput { click() }
            // Warm the actual navigation/sampling nodes before recording the frame trajectory.
            tap("week"); tap("today")
            val centres = routes.map { compose.onNodeWithTag("nav_$it").fetchSemanticsNode().boundsInRoot.center.x }
            val physicalSign = if (centres.last() >= centres.first()) 1f else -1f
            fun position(): Float {
                val cx = compose.onNodeWithTag("bottom_navigation_indicator", true).fetchSemanticsNode().boundsInRoot.center.x
                return (cx - centres.first()) / (centres.last() - centres.first()) * (routes.size - 1)
            }
            fun record(label: String, dest: String, frames: Int): List<Float> {
                val samples = mutableListOf(position())
                tap(dest)
                repeat(frames) { compose.mainClock.advanceTimeByFrame(); samples += position() }
                android.util.Log.i("GlassTabTrajectory", label + " frames/16ms=" + samples.joinToString(",") { String.format(Locale.US, "%.3f", it) })
                return samples
            }
            compose.mainClock.autoAdvance = false
            val near = record("near 0→1", "week", 24)
            assertEquals(1f, near.last(), .03f)
            tap("today"); compose.mainClock.advanceTimeBy(1_200)
            val far = record("far 0→3", "settings", 26)
            assertEquals(3f, far.last(), .04f)
            compose.onNodeWithTag("nav_settings").assertIsSelected()
            val forward = record("retarget out 3→0", "today", 4)
            val reverse = record("retarget back →3", "settings", 26)
            assertEquals(forward.last(), reverse.first(), .025f)
            assertEquals(3f, reverse.last(), .04f)
            compose.onNodeWithTag("nav_settings").assertIsSelected()
            for (path in listOf(near, far, forward, reverse)) {
                assertTrue("Tap should travel through intermediate positions: $path", path.distinct().size > 3)
            }
            for (path in listOf(near, far)) {
                val distance = path.last() - path.first()
                val steps = path.zipWithNext { a, b -> b - a }
                assertTrue("No pager pre-jump may appear in the first frame: $path", steps.first() < .075f * distance)
                assertTrue("One frame must not skip an intervening tab: $steps", steps.max() < .18f * distance)
                assertTrue("The selection travels forward throughout: $steps", steps.min() >= -.01f)
            }
            assertTrue("Reversal should preserve incoming velocity and then brake: $reverse",
                reverse.take(4).min() < reverse.first() - .04f)

            tap("today"); compose.mainClock.advanceTimeBy(1_200)
            val outgoing = record("long tap before page takeover", "settings", 3)
            val pager = compose.onNodeWithTag("main_pager")
            fun realPagePosition(): Float {
                val viewport = pager.fetchSemanticsNode().layoutInfo.coordinates
                val tags = routes.map { hasTestTag("page_$it") }.reduce { a, b -> a or b }
                val node = compose.onAllNodes(tags, true).fetchSemanticsNodes().first()
                val route = node.config[SemanticsProperties.TestTag].removePrefix("page_")
                val coords = node.layoutInfo.coordinates
                return routes.indexOf(route) - physicalSign * viewport.localPositionOf(coords, Offset.Zero).x / coords.size.width
            }
            pager.performTouchInput {
                down(center)
                moveBy(Offset(physicalSign * width * .15f, 0f), delayMillis = 35)
            }
            compose.mainClock.advanceTimeByFrame()
            val taken = position()
            assertTrue("Taking over the pre-jumped page must not teleport the lens (${outgoing.last()} → $taken)",
                abs(taken - outgoing.last()) < .55f)
            compose.mainClock.advanceTimeBy(600)
            assertEquals("Finger owns page displacement after the previous lead decays", realPagePosition(), position(), .035f)
            pager.performTouchInput { moveBy(Offset(physicalSign * width * .15f, 0f), delayMillis = 48) }
            compose.mainClock.advanceTimeByFrame()
            assertEquals("Later moves are tracked directly", realPagePosition(), position(), .035f)
            pager.performTouchInput { cancel() }
            compose.mainClock.advanceTimeBy(1_000)
            assertEquals(realPagePosition(), position(), .035f)
        } finally {
            compose.mainClock.autoAdvance = true
            runBlocking { repository.update { it.copy(settings = old) } }
        }
    }
}
