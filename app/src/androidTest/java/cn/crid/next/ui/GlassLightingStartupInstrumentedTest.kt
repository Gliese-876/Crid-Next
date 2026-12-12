package cn.crid.next.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CoroutineScope
import kotlin.math.abs
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class GlassLightingStartupInstrumentedTest {
    @get:Rule val compose = createComposeRule(effectContext = object : MotionDurationScale {
        override val scaleFactor = 1f
    })

    @Test fun poseReceivedDuringFirstLayoutIsAlreadyUsedByTheFirstDraw() = compose.runOnUiThread {
        var sensor: Offset? = null
        val light = GlassMotion(true) { sensor }
        assertEquals(Offset.Zero, light.tilt)
        val measured = Offset(-.35f, .79f)
        sensor = measured
        assertEquals(measured, light.tiltForDraw())
        sensor = Offset.Zero
        assertEquals("Following draws use the continuous light", measured, light.tiltForDraw())
    }

    @Test fun lateSensorAndReadbackAdjustVisibleGlassWithoutAnUnlitFrameOrAnImmediateJump() {
        val motion = GlassMotion(true)
        lateinit var scope: CoroutineScope
        lateinit var orientation: GlassTiltTransition
        lateinit var appearance: GlassAppearance
        compose.setContent {
            scope = rememberCoroutineScope()
            orientation = remember { GlassTiltTransition(motion, scope) }
            val paper = remember { SolidColorBackdrop(Color(0xff333339)) }
            appearance = rememberGlassAppearance(paper, fallbackDark = true)
            MaterialTheme(colorScheme = cridColorScheme(true).withLiquidGlassColors(true)) {
                CompositionLocalProvider(LocalLiquidGlassDark provides true, LocalGlassMotion provides motion,
                    LocalPageChromeAppearance provides appearance, LocalGlassBackground provides paper, LocalGlassPage provides paper) {
                    Box(Modifier.fillMaxSize().background(paper.color)) {
                        Row(Modifier.align(Alignment.TopCenter).padding(top = 68.dp).testTag("startup_tools")) {
                            PageToolbarActions {
                                Spacer(Modifier.size(134.dp, 48.dp))
                            }
                        }
                        Box(Modifier.align(Alignment.Center)) {
                            AnimatedOverflowMenu(true, {}, {}, Modifier.testTag("startup_menu")) {
                                DropdownMenuItem(text = { Text("Actions") }, onClick = {})
                            }
                        }
                        CridBottomNavigation(listOf("today" to "Today", "week" to "Week", "plans" to "Plans"),
                            "today", { 0f }, {}, Modifier.align(Alignment.BottomCenter), paper, dark = true)
                    }
                }
            }
        }
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
        try {
            val tags = listOf("startup_tools", "startup_menu", "bottom_navigation")
            val pose = Offset(.84f, -.42f)
            val latePose = Offset(-.76f, .45f)
            val before = tags.map(::pixels)
            val unletteredToolbar = before.first()
            assertTrue("The neutral toolbar should already reflect light without a sensor sample",
                unletteredToolbar.max() - unletteredToolbar.sortedArray()[unletteredToolbar.size / 2] > 4)
            compose.mainClock.advanceTimeBy(1_000)
            compose.runOnIdle {
                orientation.update(pose)
                appearance.update(.2f, 1f)
                assertEquals(Offset.Zero, motion.tilt)
                assertEquals(0f, appearance.detail, 0f)
            }
            tags.forEachIndexed { i, tag -> assertEquals("$tag at first sensor delivery", 0, difference(before[i], pixels(tag))) }
            compose.mainClock.advanceTimeBy(96)
            compose.runOnIdle {
                assertTrue(motion.tilt.x in .01f.. .80f)
                assertTrue(appearance.detail in .01f.. .95f)
                val visible = motion.tilt
                orientation.update(latePose)
                assertEquals("A revised first reading must retarget from the current frame", visible, motion.tilt)
            }
            val middle = tags.map(::pixels)
            compose.mainClock.advanceTimeBy(650)
            compose.runOnIdle {
                assertEquals(latePose, motion.tilt)
                assertEquals(1f, appearance.detail, .001f)
            }
            tags.forEachIndexed { i, tag ->
                val final = pixels(tag)
                assertTrue("$tag must show an intermediate highlight", difference(before[i], middle[i]) > 0)
                assertTrue("$tag must finish moving after the intermediate frame", difference(middle[i], final) > 0)
            }
            compose.runOnIdle {
                orientation.stop()
                orientation.update(Offset.Zero)
                assertEquals("A paused listener must keep the last light", latePose, motion.tilt)
                orientation = GlassTiltTransition(motion, scope)
                orientation.update(Offset.Zero)
                assertEquals("Resuming starts at the visible light", latePose, motion.tilt)
            }
            compose.mainClock.advanceTimeBy(650)
            compose.runOnIdle { assertEquals(Offset.Zero, motion.tilt) }
        } finally {
            compose.runOnIdle { orientation.stop() }
            compose.mainClock.autoAdvance = true
        }
    }

    private fun pixels(tag: String): IntArray {
        val image = compose.onNodeWithTag(tag, useUnmergedTree = true).captureToImage().toPixelMap()
        return IntArray(image.width * image.height) { i -> (image[i % image.width, i / image.width].green * 255f).toInt() }
    }

    private fun difference(a: IntArray, b: IntArray): Int = a.indices.count { abs(a[it] - b[it]) > 2 }
}
