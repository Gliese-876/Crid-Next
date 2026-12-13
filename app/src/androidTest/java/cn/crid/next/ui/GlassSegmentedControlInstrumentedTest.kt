package cn.crid.next.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.width
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PixelMap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class GlassSegmentedControlInstrumentedTest {
    @get:Rule val compose = createComposeRule(effectContext = object : MotionDurationScale {
        override val scaleFactor = 1f
    })
    private val options = listOf(GlassSegment(0, "Home", tag = "home"),
        GlassSegment(1, "Music", tag = "music"), GlassSegment(2, "Saved", tag = "saved"))
    private val calls = mutableListOf<Int>()
    private var contrast by mutableFloatStateOf(0f)
    private var reduced by mutableStateOf(false)
    private var enabled by mutableStateOf(true)

    private fun install(rtl: Boolean = false, width: Int = 300, fontScale: Float = 1f,
                        choices: List<GlassSegment<Int>> = options) {
        compose.setContent {
            val colors = lightColorScheme(surfaceContainer = Color(0xFF79DAE6),
                onSurface = Color(0xFF132125), onSurfaceVariant = Color(0xFF26353A))
            var value by remember { mutableIntStateOf(0) }
            val density = LocalDensity.current
            MaterialTheme(colorScheme = colors) {
                CompositionLocalProvider(LocalGlassMotion provides remember(reduced) { GlassMotion(!reduced) },
                    LocalGlassContrast provides contrast, LocalLiquidGlassDark provides false,
                    LocalLayoutDirection provides if (rtl) LayoutDirection.Rtl else LayoutDirection.Ltr,
                    LocalDensity provides Density(density.density, fontScale)) {
                    Box(Modifier.fillMaxSize().background(colors.surfaceContainer), contentAlignment = Alignment.Center) {
                        Box(Modifier.width(width.dp)) {
                            GlassSegmentedControl(choices, value, { calls += it; value = it }, AppSurfaceRole.Raised, enabled)
                        }
                    }
                }
            }
        }
    }

    private fun track() = compose.onNodeWithTag("glass_segment_track")
    private fun lens() = compose.onNodeWithTag("glass_segment_lens")

    /** Exclude the cap's shoulder and measure the real central text strokes. */
    private fun inkWidth(pixels: PixelMap, index: Int): Int {
        var first = pixels.width
        var last = -1
        val cell = pixels.width / 3f
        for (x in ((index + .12f)*cell).toInt() until ((index + .88f)*cell).toInt())
            for (y in (pixels.height*.32f).toInt() until (pixels.height*.68f).toInt()) {
                val c = pixels[x,y]
                if (c.red < .34f && c.green < .36f && c.blue < .37f) {
                    first = minOf(first, x)
                    last = maxOf(last, x)
                }
            }
        assertTrue("Expected the label to contain readable strokes", last >= first)
        return last - first + 1
    }

    @Test fun travellingLensRefractsTheRealInkAndTrackAndCommitsOnceOnRelease() {
        install()
        val first = compose.onNodeWithTag("home")
        first.assertIsSelected().assert(SemanticsMatcher.expectValue(SemanticsProperties.Role, Role.RadioButton))
        lens().assertDoesNotExist()
        val rest = track().captureToImage().toPixelMap()
        track().performTouchInput { down(Offset(width / 6f, centerY)) }
        lens().assertExists()
        val held = track().captureToImage().toPixelMap()
        assertTrue("Pressed label should magnify inside the cap: ${inkWidth(rest,0)} → ${inkWidth(held,0)}",
            inkWidth(held,0) > inkWidth(rest,0) * 1.05f)
        track().performTouchInput { moveTo(Offset(centerX, centerY), delayMillis = 140) }
        first.assertIsSelected()
        compose.runOnIdle { assertTrue(calls.isEmpty()) }
        val moving = track().captureToImage().toPixelMap()
        val sample = moving[moving.width/2, (moving.height * .28f).toInt()]
        assertTrue("The moving glass should transmit the cyan track ($sample)", sample.blue > sample.red + .13f)
        assertTrue("The far label keeps its original strokes", kotlin.math.abs(inkWidth(rest,2) - inkWidth(moving,2)) <= 1)
        track().performTouchInput { up() }
        compose.onNodeWithTag("music").assertIsSelected()
        lens().assertDoesNotExist()
        val settled = track().captureToImage().toPixelMap()
        assertTrue("The new selected label settles to normal size", inkWidth(moving,1) > inkWidth(settled,1) * 1.05f)
        compose.runOnIdle { assertEquals(listOf(1), calls) }
    }

    @Test fun rtlDragUsesThePhysicalItemAndCancelOrOutsideReleaseRestoresSelection() {
        install(rtl = true)
        track().performTouchInput {
            down(Offset(width*5f/6f, centerY)); moveTo(Offset(width/6f, centerY), delayMillis = 160); cancel()
        }
        compose.onNodeWithTag("home").assertIsSelected()
        track().performTouchInput {
            down(Offset(width*5f/6f, centerY)); moveTo(Offset(width/6f, centerY), delayMillis = 150)
            moveTo(Offset(width/6f, -height.toFloat()), delayMillis = 100); up()
        }
        compose.runOnIdle { assertTrue(calls.isEmpty()) }
        track().performTouchInput {
            down(Offset(width*5f/6f, centerY)); moveTo(Offset(width/6f, centerY), delayMillis = 150); up()
        }
        compose.onNodeWithTag("saved").assertIsSelected()
        compose.onNodeWithTag("music").performClick()
        compose.onNodeWithTag("home").performClick()
        compose.runOnIdle { assertEquals(listOf(2, 1, 0), calls) }
    }

    @Test fun accessibilityPreferencesKeepTheSolidSelectedControlAndNativeTap() {
        install()
        for (highContrast in listOf(true,false)) {
            compose.runOnIdle { reduced = !highContrast; contrast = if (highContrast) 1f else 0f }
            track().performTouchInput { down(center) }
            lens().assertDoesNotExist()
            track().performTouchInput { up() }
            compose.onNodeWithTag("music").assertIsSelected()
        }
    }

    @Test fun disabledChoicesIgnoreTapsAndSwipesUntilTheSaveFinishes() {
        install()
        compose.runOnIdle { enabled = false }
        compose.onNodeWithTag("music").assertIsNotEnabled().performTouchInput { click() }
        track().performTouchInput { swipeRight() }
        compose.onNodeWithTag("home").assertIsSelected()
        lens().assertDoesNotExist()
        compose.runOnIdle {
            assertTrue(calls.isEmpty())
            enabled = true
        }
        compose.onNodeWithTag("music").assertIsEnabled().performClick().assertIsSelected()
        compose.runOnIdle { assertEquals(listOf(1), calls) }
    }

    @Test fun longLabelsWrapAtLargeFontSizesAndRetainTheExistingChipActions() {
        val wide = listOf(GlassSegment(0,"Early classes"), GlassSegment(1,"Lunch break"), GlassSegment(2,"Evening classes"))
        install(width = 185, fontScale = 1.75f, choices = wide)
        track().assertDoesNotExist()
        compose.onNodeWithText("Lunch break").assertIsDisplayed().performClick().assertIsSelected()
        compose.runOnIdle { assertEquals(listOf(1), calls) }
    }

    @Test fun unequalLabelsShareOneTrackAndScrubToTheirMeasuredRtlSlots() {
        val options = listOf(GlassSegment(0, "Hide", tag = "short"), GlassSegment(1, "Evening break", tag = "long"))
        install(rtl = true, width = 175, choices = options)
        val short = compose.onNodeWithTag("short").fetchSemanticsNode().boundsInRoot
        val long = compose.onNodeWithTag("long").fetchSemanticsNode().boundsInRoot
        val origin = track().fetchSemanticsNode().boundsInRoot.topLeft
        assertTrue(short.center.x > long.center.x && long.width > short.width * 1.25f)
        track().performTouchInput { down(short.center - origin); moveTo(long.center - origin, delayMillis = 150); up() }
        compose.onNodeWithTag("long").assertIsSelected()
        compose.runOnIdle { assertEquals(listOf(1), calls) }
    }
}
