package cn.crid.next.ui

import android.graphics.Bitmap
import android.util.Log
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.platform.app.InstrumentationRegistry
import cn.crid.next.MainActivity
import cn.crid.next.core.Language
import cn.crid.next.core.ThemeMode
import cn.crid.next.data.AppRepository
import kotlinx.coroutines.runBlocking
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import kotlin.math.abs
import kotlin.math.roundToInt
import java.util.Locale

class GlassTabLandingInstrumentedTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()

    @Test fun opticalInkReturnsContinuouslyToTheActualTabAfterDragAndTap() {
        val repository = AppRepository.get(compose.activity)
        val saved = repository.state.value.settings
        try {
            runBlocking { repository.update { it.copy(settings = saved.copy(theme = ThemeMode.LIGHT,
                language = Language.EN, liquidGlassEnabled = true, hapticFeedbackEnabled = false)) } }
            compose.onNodeWithTag("nav_today").performClick()
            val bar = compose.onNodeWithTag("bottom_navigation")
            fun point(route: String): Offset = compose.onNodeWithTag("nav_$route").fetchSemanticsNode().boundsInRoot.center -
                bar.fetchSemanticsNode().boundsInRoot.topLeft
            fun trace(route: String, label: String): Float {
                val origin = bar.fetchSemanticsNode().boundsInRoot.topLeft
                val glyph = compose.onNodeWithTag("nav_icon_$route", true).fetchSemanticsNode().boundsInRoot.translate(-origin)
                val x = glyph.left.roundToInt()
                val y = glyph.top.roundToInt()
                val w = glyph.width.roundToInt()
                val h = glyph.height.roundToInt()
                fun frame(): IntArray {
                    val image = bar.captureToImage().asAndroidBitmap()
                    return IntArray(w * h).also { image.getPixels(it, 0, w, x, y, w, h) }
                }
                val frames = mutableListOf<IntArray>()
                repeat(58) { compose.mainClock.advanceTimeByFrame(); frames += frame() }
                val rest = frames.last()
                // Measure the real dark strokes in the final icon, excluding the bright, changing glass.
                val ink = rest.indices.filter { ((rest[it] ushr 8) and 255) < 135 }
                assertTrue("The settled icon must be visible on the reference plate", ink.size >= 25)
                fun delta(a: IntArray, b: IntArray) = ink.sumOf { index ->
                    abs(((a[index] ushr 8) and 255) - ((b[index] ushr 8) and 255))
                }.toFloat() / ink.size
                val errors = frames.map { delta(it, rest) }
                val steps = frames.zipWithNext { a,b -> delta(a,b) }
                // Ignore the route-colour change and acceleration at the start of the gesture;
                // a dimmed duplicate must never be replaced by a fully opaque resting glyph.
                val late = steps.drop(13).max()
                val lastDifferent = errors.indexOfLast { it > 2f }.coerceAtLeast(0)
                val minInk = frames.drop(13).minOf { frame -> frame.count { ((it ushr 8) and 255) < 143 } }
                val restInk = rest.count { ((it ushr 8) and 255) < 143 }
                Log.i("GlassTabLanding", "$label: max late per-frame ink step=$late, final step=${steps[lastDifferent]}, last moving frame=$lastDifferent; error/16ms=" +
                    errors.joinToString(",") { String.format(Locale.US, "%.1f", it) })
                if (InstrumentationRegistry.getArguments().getString("saveGlassLanding") == "true") {
                    val sheet = Bitmap.createBitmap(w * 10, h * 6, Bitmap.Config.ARGB_8888)
                    frames.forEachIndexed { i, data -> sheet.setPixels(data, 0, w, i % 10 * w, i / 10 * h, w, h) }
                    InstrumentationRegistry.getInstrumentation().targetContext.cacheDir.resolve("glass-landing-$label.png")
                        .outputStream().use { sheet.compress(Bitmap.CompressFormat.PNG, 100, it) }
                    sheet.recycle()
                }
                assertTrue("The icon must still be visible while the lens lands ($minInk/$restInk strokes)", minInk > restInk * .6f)
                assertTrue("The final handoff must not replace the glyph in a single frame: ${steps[lastDifferent]}/255",
                    steps[lastDifferent] < 6f)
                return late
            }
            val start = point("today")
            val end = point("week")
            bar.performTouchInput { down(start); moveTo(end, delayMillis = 160) }
            compose.waitForIdle() // the finger rests on the destination before release
            compose.mainClock.autoAdvance = false
            bar.performTouchInput { advanceEventTime(160); up() }
            val dragStep = trace("week", "drag")
            compose.onNodeWithTag("nav_week").assertIsSelected()
            compose.onNodeWithTag("nav_settings").performTouchInput { click() }
            val tapStep = trace("settings", "tap")
            compose.onNodeWithTag("nav_settings").assertIsSelected()
            assertTrue("Ink must not blink at the end of a drag ($dragStep/255)", dragStep < 25f)
            assertTrue("Ink must not blink at the end of a tap ($tapStep/255)", tapStep < 25f)
        } finally {
            compose.mainClock.autoAdvance = true
            runBlocking { repository.update { it.copy(settings = saved) } }
        }
    }

    @Test fun movingDragKeepsItsSilhouetteAcrossPointerUp() {
        val repository = AppRepository.get(compose.activity)
        val saved = repository.state.value.settings
        try {
            runBlocking { repository.update { it.copy(settings = saved.copy(language = Language.EN, liquidGlassEnabled = true)) } }
            compose.onNodeWithTag("nav_today").performClick()
            val bar = compose.onNodeWithTag("bottom_navigation")
            val origin = bar.fetchSemanticsNode().boundsInRoot.topLeft
            fun tab(route: String) = compose.onNodeWithTag("nav_$route").fetchSemanticsNode().boundsInRoot.center - origin
            fun cap() = compose.onNodeWithTag("bottom_navigation_indicator", true).fetchSemanticsNode().boundsInRoot
            val start = tab("today")
            val stride = tab("week").x - start.x
            val rest = cap()
            compose.mainClock.autoAdvance = false
            bar.performTouchInput { down(start) }
            compose.mainClock.advanceTimeBy(240)
            // Build real stretch and then decelerate, releasing between stops while
            // the finger, displaced glass and velocity-based release still differ.
            for (index in listOf(.17f, .39f, .68f, .97f, 1.24f, 1.43f, 1.57f, 1.65f, 1.70f, 1.73f)) {
                bar.performTouchInput { moveTo(Offset(start.x + stride * index, start.y), delayMillis = 16) }
                compose.mainClock.advanceTimeByFrame()
            }
            val dragged = cap()
            bar.performTouchInput { up() }
            compose.mainClock.advanceTimeByFrame()
            val released = cap()
            Log.i("GlassTabLanding", "Moving release: ${dragged.width}x${dragged.height} -> ${released.width}x${released.height}")
            assertTrue(dragged.width > rest.width * 1.2f)
            assertEquals("Width remains continuous at UP", dragged.width, released.width, rest.width * .05f)
            assertEquals("Height remains continuous at UP", dragged.height, released.height, rest.height * .05f)
            compose.mainClock.advanceTimeBy(1_100)
            compose.onNodeWithTag("nav_plans").assertIsSelected()
            assertEquals(rest.height, cap().height, 1f)
        } finally {
            compose.mainClock.autoAdvance = true
            runBlocking { repository.update { it.copy(settings = saved) } }
        }
    }
}
