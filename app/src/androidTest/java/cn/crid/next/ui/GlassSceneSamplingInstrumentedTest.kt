package cn.crid.next.ui

import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.wrapContentSize
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.GraphicsLayerScope
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import cn.crid.next.MainActivity
import com.kyant.backdrop.Backdrop
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class GlassSceneSamplingInstrumentedTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()

    @Test fun aChangingBackdropKeepsTheCurrentTintUntilItCanFadeToTheNewOne() {
        var source by mutableStateOf(SolidColorBackdrop(Color.Black))
        lateinit var appearance: GlassAppearance
        compose.runOnUiThread {
            compose.activity.setContent { appearance = rememberGlassAppearance(source, fallbackDark = false) }
        }
        compose.runOnIdle { assertEquals(1f, appearance.darkness, 0f) }
        val previous = appearance
        compose.mainClock.autoAdvance = false
        try {
            compose.runOnUiThread { source = SolidColorBackdrop(Color.White) }
            compose.mainClock.advanceTimeBy(160)
            compose.runOnIdle {
                assertTrue(previous === appearance)
                assertTrue(appearance.darkness > 0f && appearance.darkness < 1f)
            }
            compose.mainClock.advanceTimeBy(1_400)
            compose.runOnIdle { assertEquals(0f, appearance.darkness, 0f) }
        } finally { compose.mainClock.autoAdvance = true }
    }

    @Test fun readbackPreservesColourChannelsAndReplacesThePreviousFrame() {
        lateinit var layer: GraphicsLayer
        compose.runOnUiThread { compose.activity.setContent { layer = rememberGraphicsLayer() } }
        val grid = IntSize(12, 6)
        val colors = listOf(Color(0xffea4653), Color(0x80482ace), Color(0xff33e675))
        GlassSampleBuffer(grid).use { buffer ->
            for (reverse in listOf(false, true)) {
                val stripes = if (reverse) colors.reversed() else colors
                compose.runOnIdle {
                    layer.record(Density(1f), LayoutDirection.Ltr, grid) {
                        stripes.forEachIndexed { i, c -> drawRect(c, Offset(i * 4f, 0f), Size(4f, 6f)) }
                    }
                }
                val pixels = runBlocking(Dispatchers.Default) { checkNotNull(buffer.read(layer)) }
                stripes.forEachIndexed { i, c ->
                    val expected = c.toArgb()
                    val actual = pixels[3 * grid.width + i * 4 + 1]
                    for (shift in listOf(0, 8, 16, 24)) {
                        val delta = ((actual ushr shift) and 255) - ((expected ushr shift) and 255)
                        assertTrue("Unexpected RGBA channel: expected ${expected.toUInt()}, got ${actual.toUInt()}",
                            kotlin.math.abs(delta) <= 2)
                    }
                }
            }
        }
    }

    @Test fun sceneOutsideTheClippedFootprintCannotChangePolarity() = verifyClippedFootprint(LayoutDirection.Ltr)

    @Test fun sceneOutsideTheMirroredClippedFootprintCannotChangePolarity() = verifyClippedFootprint(LayoutDirection.Rtl)

    private fun verifyClippedFootprint(direction: LayoutDirection) {
        var appearance: GlassAppearance? = null
        compose.runOnUiThread {
            compose.activity.setContent {
                CompositionLocalProvider(LocalLayoutDirection provides direction) {
                    val source = rememberGlassBackdrop()
                    Box(Modifier.fillMaxSize()) {
                        Box(source.capture(Modifier.matchParentSize()).drawBehind {
                            drawRect(Color.Black)
                            val visibleWidth = 74.dp.toPx()
                            // The clipping box below is at logical Start, also on an RTL device.
                            val left = if (layoutDirection == LayoutDirection.Ltr) 0f else size.width - visibleWidth
                            drawRect(Color.White, Offset(left, 0f), Size(visibleWidth, size.height))
                        })
                        // Most of the measured control lies outside the clipping ancestor.
                        Box(Modifier.size(74.dp, 64.dp).clipToBounds()) {
                            appearance = rememberGlassAppearance(source, fallbackDark = true)
                            Box(Modifier.wrapContentSize(Alignment.CenterStart, unbounded = true)
                                .requiredSize(260.dp, 64.dp)
                                .liquidGlassSurface(source, CircleShape, dark = true, appearance = appearance))
                        }
                    }
                }
            }
        }
        compose.waitUntil(8_000) { appearance?.darkness == 0f }
    }

    @Test fun rtlControlsSampleTheirOwnFootprintsAndStopSamplingAtRest() {
        val reads = AtomicInteger()
        var start: GlassAppearance? = null
        var end: GlassAppearance? = null
        var reversed by mutableStateOf(false)
        compose.runOnUiThread {
            compose.activity.setContent {
                val source = rememberGlassBackdrop()
                val observed = remember(source) {
                    object : Backdrop {
                        override val isCoordinatesDependent = true
                        override fun DrawScope.drawBackdrop(
                            density: Density, coordinates: LayoutCoordinates?, layerBlock: (GraphicsLayerScope.() -> Unit)?,
                        ) {
                            // Only the readback samples are this small. Normal control draws are ~72dp.
                            if (size.width <= 16f && size.height <= 8f) reads.incrementAndGet()
                            with(source) { drawBackdrop(density, coordinates, layerBlock) }
                        }
                    }
                }
                CompositionLocalProvider(LocalLayoutDirection provides LayoutDirection.Rtl) {
                    Box(Modifier.fillMaxSize()) {
                        Box(source.capture(Modifier.matchParentSize()).drawBehind {
                            drawRect(if (reversed) Color.Black else Color.White)
                            drawRect(if (reversed) Color.White else Color.Black,
                                Offset.Zero, Size(size.width / 2f, size.height))
                        })
                        start = rememberGlassAppearance(observed, fallbackDark = false)
                        end = rememberGlassAppearance(observed, fallbackDark = false)
                        Box(Modifier.align(Alignment.CenterStart).size(72.dp)
                            .liquidGlassSurface(observed, CircleShape, false, appearance = start))
                        Box(Modifier.align(Alignment.CenterEnd).size(72.dp)
                            .liquidGlassSurface(observed, CircleShape, false, appearance = end))
                    }
                }
            }
        }
        compose.waitUntil(8_000) { start?.darkness == 0f && end?.darkness == 1f && reads.get() >= 2 }
        compose.runOnIdle { reversed = true }
        compose.waitUntil(8_000) { start?.darkness == 1f && end?.darkness == 0f }
        compose.waitForIdle()
        // Allow one final coalesced sample. An idle view must no longer drive GPU readbacks.
        Thread.sleep(450)
        val settled = reads.get()
        Thread.sleep(420)
        assertEquals(settled, reads.get())
    }
}
