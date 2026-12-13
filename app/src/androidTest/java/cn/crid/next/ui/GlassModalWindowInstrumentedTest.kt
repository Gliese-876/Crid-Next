package cn.crid.next.ui

import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.GraphicsLayerScope
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import cn.crid.next.MainActivity
import com.kyant.backdrop.Backdrop
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class GlassModalWindowInstrumentedTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()
    private val red = Color(0xffd92927)
    private val green = Color(0xff29c331)
    private val blue = Color(0xff203aca)

    private var activityColor by mutableStateOf(red)
    private var panelColor by mutableStateOf(green)
    private var parentOpen by mutableStateOf(true)
    private var alertOpen by mutableStateOf(false)
    private lateinit var stack: GlassWindows
    private var dim = 0f

    @OptIn(ExperimentalMaterial3Api::class)
    private fun install(sheet: Boolean) {
        compose.runOnUiThread {
            compose.activity.setContent {
                val paper = remember { SolidColorBackdrop(Color.White) }
                stack = remember { GlassWindows(paper) }
                MaterialTheme(colorScheme = cridColorScheme(false).withLiquidGlassColors(false)) {
                    CompositionLocalProvider(LocalGlassWindow provides stack.root, LocalGlassPage provides paper,
                        LocalLiquidGlassDark provides false, LocalGlassBackground provides paper) {
                        Box(Modifier.fillMaxSize().asWindowSource(stack.root).background(activityColor))
                        if (parentOpen) {
                            if (sheet) {
                                AppBottomSheet(onDismissRequest = {}, sheetState = rememberModalBottomSheetState(true)) {
                                    Box(Modifier.fillMaxWidth().fillMaxHeight(.89f).background(panelColor).testTag("parent"))
                                }
                            } else AnimatedAppDialog(onDismissRequest = {}, fullScreen = true) {
                                Box(Modifier.fillMaxSize().background(panelColor).testTag("parent"))
                            }
                        }
                        // Sibling windows are how CourseDetailsSheet opens its delete confirmation.
                        if (alertOpen) AnimatedAppAlertDialog(
                            onDismissRequest = { alertOpen = false }, title = {}, confirmButton = {},
                            text = {
                                dim = requireNotNull(LocalGlassWindow.current).dim.alpha
                                Spacer(Modifier.size(128.dp, 54.dp).testTag("glass_probe"))
                            },
                        )
                    }
                }
            }
        }
        compose.onNodeWithTag("parent").assertExists()
        compose.waitForIdle()
    }

    private fun probe(): Color {
        val pixels = compose.onNodeWithTag("glass_probe").captureToImage().toPixelMap()
        return pixels[pixels.width / 2, pixels.height / 2]
    }

    private fun expectHue(source: Color, channel: (Color) -> Float): Color {
        var last = Color.Transparent
        try {
            compose.waitUntil(8_000) {
                last = probe()
                // Native dim is applied before optical scattering. Verify which
                // source is transmitted relative to its actual remaining signal.
                channel(last) > maxOf(.015f, .12f * (1f - dim) * channel(source))
            }
        } catch (t: androidx.compose.ui.test.ComposeTimeoutException) {
            throw AssertionError("Expected live window hue, sampled $last; channel difference ${channel(last)}", t)
        }
        return last
    }

    @Test fun alertReadsTheImmediatelyPrecedingWindowAndKeepsWorkingWhenThatWindowCloses() {
        install(sheet = false)
        compose.runOnIdle { assertTrue(stack.root.capture == null); alertOpen = true }
        val before = expectHue(green) { it.green - maxOf(it.red, it.blue) }
        // A full-screen form hides the Activity. No Activity capture is needed behind the form.
        compose.runOnIdle { assertTrue(stack.root.capture == null); activityColor = blue }
        val after = expectHue(green) { it.green - maxOf(it.red, it.blue) }
        assertTrue("The obscured Activity must not contribute colour", maxOf(
            kotlin.math.abs(before.red-after.red), kotlin.math.abs(before.green-after.green),
            kotlin.math.abs(before.blue-after.blue)) <= 2f/255f)
        compose.runOnIdle { panelColor = red }
        expectHue(red) { it.red - maxOf(it.green, it.blue) }
        compose.runOnIdle { parentOpen = false }
        expectHue(blue) { it.blue - maxOf(it.red, it.green) }
        compose.runOnIdle { alertOpen = false }
        compose.waitUntil(4_000) { stack.root.capture == null }
    }

    @Test fun aConfirmationAboveASheetSamplesItsVisibleLiveContent() {
        install(sheet = true)
        compose.runOnIdle { alertOpen = true }
        expectHue(green) { it.green - maxOf(it.red, it.blue) }
        compose.runOnIdle { panelColor = blue }
        expectHue(blue) { it.blue - maxOf(it.red, it.green) }
        compose.runOnIdle { alertOpen = false; parentOpen = false }
        compose.waitUntil(4_000) { stack.root.capture == null }
    }

    @Test fun aTallReadingPanelBecomesOpaqueAndReleasesItsWindowCapture() {
        var heightFraction by mutableFloatStateOf(.45f)
        compose.runOnUiThread {
            compose.activity.setContent {
                val paper = remember { SolidColorBackdrop(Color.White) }
                stack = remember { GlassWindows(paper) }
                MaterialTheme(colorScheme = cridColorScheme(false).withLiquidGlassColors(false)) {
                    CompositionLocalProvider(LocalGlassWindow provides stack.root, LocalGlassPage provides paper,
                        LocalGlassBackground provides paper, LocalLiquidGlassDark provides false) {
                        Box(Modifier.fillMaxSize().asWindowSource(stack.root).background(activityColor))
                        AnimatedAppDialog(onDismissRequest = {}) {
                            AppModalSurface(Modifier.width(190.dp).fillMaxHeight(heightFraction)) {
                                dim = requireNotNull(LocalGlassWindow.current).dim.alpha
                                Spacer(Modifier.fillMaxSize().testTag("glass_probe"))
                            }
                        }
                    }
                }
            }
        }
        expectHue(red) { it.red - maxOf(it.green, it.blue) }
        compose.runOnIdle { heightFraction = .97f }
        compose.waitUntil(4_000) { stack.root.capture == null }
        val opaque = probe()
        compose.runOnIdle { activityColor = blue }
        val after = probe()
        assertTrue("Expanded reading panel should keep its paper ($opaque → $after)",
            opaque.red > .9f && opaque.blue > .9f && opaque == after)
        compose.runOnIdle { heightFraction = .45f }
        expectHue(blue) { it.blue - maxOf(it.red, it.green) }
    }

    @Test fun refractionKeepsAMovingBoundaryRegisteredAcrossTwoNativeWindows() {
        var shift by mutableStateOf((-18).dp)
        var boundaryX = 0f
        var fieldLeft = 0f
        var fieldRight = 0f
        var probeX = 0f
        compose.runOnUiThread {
            compose.activity.setContent {
                val paper = remember { SolidColorBackdrop(Color.White) }
                stack = remember { GlassWindows(paper) }
                MaterialTheme(colorScheme = cridColorScheme(false)) {
                    CompositionLocalProvider(LocalGlassWindow provides stack.root, LocalGlassPage provides paper,
                        LocalGlassBackground provides paper, LocalLiquidGlassDark provides false) {
                        Box(Modifier.fillMaxSize().asWindowSource(stack.root).background(Color.White))
                        AnimatedAppDialog(onDismissRequest = {}, fullScreen = true) {
                            Box(Modifier.fillMaxSize(), contentAlignment = androidx.compose.ui.Alignment.Center) {
                                // Both reference bands must see solid colour after either shift.
                                // On wider screens a 270dp field lets the paper into one band.
                                Box(Modifier.offset(x = shift).fillMaxWidth().height(200.dp).onGloballyPositioned {
                                    val y = it.size.height / 2f
                                    fieldLeft = it.localToScreen(Offset(0f, y)).x
                                    fieldRight = it.localToScreen(Offset(it.size.width.toFloat(), y)).x
                                    boundaryX = it.localToScreen(Offset(it.size.width / 2f, y)).x
                                }.drawBehind {
                                    drawRect(Color(0xffd02c20))
                                    drawRect(Color(0xff2050d0), Offset(center.x, 0f), Size(center.x, size.height))
                                }.testTag("parent"))
                            }
                        }
                        if (alertOpen) AnimatedAppAlertDialog(onDismissRequest = {}, title = {}, confirmButton = {},
                            text = {
                                Box(Modifier.fillMaxWidth().height(42.dp).onGloballyPositioned {
                                    probeX = it.localToScreen(Offset.Zero).x
                                }.testTag("glass_probe"))
                            })
                    }
                }
            }
        }
        compose.onNodeWithTag("parent").assertExists()
        compose.runOnIdle { alertOpen = true }
        fun checkBoundary() {
            var error = Float.POSITIVE_INFINITY
            var sample = 0
            compose.waitUntil(8_000) {
                val p = compose.onNodeWithTag("glass_probe").captureToImage().toPixelMap()
                val expected = boundaryX - probeX
                val redBand = p.width / 12 until p.width / 5
                val blueBand = 4 * p.width / 5 until 11 * p.width / 12
                assertTrue("Red reference band must be inside the red field at $shift",
                    probeX + redBand.first >= fieldLeft && redBand.last < expected)
                assertTrue("Blue reference band must be inside the blue field at $shift",
                    blueBand.first > expected && probeX + blueBand.last < fieldRight)
                val values = FloatArray(p.width) { x -> p[x, p.height / 2].let { it.red - it.blue } }
                val left = values.sliceArray(redBand).average().toFloat()
                val right = values.sliceArray(blueBand).average().toFloat()
                val middle = (left + right) / 2
                val index = (1 until p.width).firstOrNull { values[it - 1] > middle && values[it] <= middle }
                if (index != null && left - right > .06f) {
                    val x = index - .5f + (values[index-1] - middle) / (values[index-1] - values[index])
                    error = kotlin.math.abs(x - expected)
                }
                if (sample++ % 20 == 0 && error > 2.5f) {
                    android.util.Log.i("GlassWindows", "Boundary after shift=$shift, width=${p.width}, " +
                        "source=$boundaryX, probe=$probeX, expected=$expected, index=$index, " +
                        "error=$error, left=$left, right=$right")
                }
                error <= 2.5f
            }
            android.util.Log.i("GlassWindows", "Moving colour boundary error = $error px")
        }
        checkBoundary()
        compose.runOnIdle { shift = 26.dp }
        checkBoundary()
    }

    @Test fun growingPanelTracesTheProjectedPixelsWithoutRemeasuringTheForm() {
        val sizes = mutableListOf<Pair<Int, Float>>()
        val source = object : Backdrop {
            override val isCoordinatesDependent = true
            override fun DrawScope.drawBackdrop(density: Density, coordinates: LayoutCoordinates?,
                layerBlock: (GraphicsLayerScope.() -> Unit)?) {
                drawRect(green)
                if (size.width <= 16 || coordinates?.isAttached != true) return
                val width = coordinates.size.width
                val start = coordinates.localToScreen(Offset.Zero)
                val end = coordinates.localToScreen(Offset(width.toFloat(), 0f))
                sizes += width to (end.x - start.x)
            }
        }
        var show by mutableStateOf(false)
        var formWidth = 0
        compose.runOnUiThread {
            compose.activity.setContent {
                val origin = rememberModalOrigin()
                CompositionLocalProvider(LocalLiquidGlassDark provides false, LocalGlassPage provides source) {
                    Box(Modifier.fillMaxSize(), contentAlignment = androidx.compose.ui.Alignment.Center) {
                        Box(Modifier.size(48.dp).modalOrigin(origin).testTag("trigger")
                            .clickable { origin.capture(); show = true })
                    }
                    if (show) AnimatedAppDialog(onDismissRequest = {}, origin = origin) {
                        AppModalSurface(Modifier.size(232.dp, 138.dp)) {
                            Box(Modifier.fillMaxSize().onGloballyPositioned { formWidth = it.size.width })
                        }
                    }
                }
            }
        }
        compose.onNodeWithTag("trigger").assertExists()
        compose.mainClock.autoAdvance = false
        try {
            compose.onNodeWithTag("trigger").performClick()
            repeat(15) { compose.mainClock.advanceTimeByFrame(); compose.waitForIdle() }
            compose.runOnIdle {
                val growing = sizes.filter { it.first > 0 && it.second in .25f*formWidth.. .82f*formWidth }
                assertTrue("The actual native dialog must pass through intermediate sizes ($formWidth, $sizes)", growing.isNotEmpty())
                assertTrue("The optical target must match displayed pixels, not the final form size: $growing",
                    growing.all { kotlin.math.abs(it.first - it.second) <= 2f })
            }
        } finally { compose.mainClock.autoAdvance = true }
    }
}
