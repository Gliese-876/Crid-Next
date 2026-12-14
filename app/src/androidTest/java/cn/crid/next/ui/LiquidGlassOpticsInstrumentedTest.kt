package cn.crid.next.ui

import androidx.activity.compose.setContent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SheetState
import androidx.compose.material3.SheetValue
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PixelMap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.isDialog
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import cn.crid.next.MainActivity
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import kotlin.math.abs
import kotlin.math.sqrt

class LiquidGlassOpticsInstrumentedTest {
    private val durationScale = object : MotionDurationScale {
        override var scaleFactor by mutableFloatStateOf(1f)
    }
    @get:Rule val compose = createAndroidComposeRule<MainActivity>(effectContext = durationScale)

    private val motion = GlassMotion(true)
    private var showGlass by mutableStateOf(false)
    private var reversed by mutableStateOf(false)

    /** The lens is inset 24dp vertically, with a colour boundary 8dp in from its upper edge. */
    private fun install(pattern: Boolean, material: GlassMaterial = GlassMaterial.Regular) {
        compose.runOnUiThread {
            compose.activity.setContent {
                CompositionLocalProvider(LocalGlassMotion provides motion) {
                    val source = rememberGlassBackdrop()
                    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        Box(Modifier.size(280.dp, 144.dp), contentAlignment = Alignment.Center) {
                            Box(source.capture(Modifier.matchParentSize()).drawBehind {
                                if (pattern) {
                                    val field = if (reversed) Color.Red else Color.Blue
                                    val stripe = if (reversed) Color.Blue else Color.Red
                                    drawRect(field)
                                    drawRect(stripe, Offset(0f, 32.dp.toPx()), Size(size.width, 40.dp.toPx()))
                                } else drawRect(Color(0xFF646464))
                            })
                            Box(Modifier.size(232.dp, 96.dp).testTag("lens_aperture")) {
                                if (showGlass) Box(Modifier.matchParentSize()
                                    .liquidGlassSurface(source, RoundedCornerShape(23.dp), dark = false, material = material))
                            }
                        }
                    }
                }
            }
        }
        compose.waitForIdle()
    }

    // Android's captureToImage waits for a committed frame and PixelCopies the rendered window.
    private fun capture() = compose.onNodeWithTag("lens_aperture").captureToImage().toPixelMap()

    private fun mean(image: PixelMap, left: Float, top: Float, right: Float, bottom: Float,
                     channel: (Color) -> Float): Float {
        var sum = 0f
        var count = 0
        val x0 = (left * image.width).toInt()
        val y0 = (top * image.height).toInt()
        for (y in y0 until (bottom * image.height).toInt().coerceAtLeast(y0 + 1)) {
            for (x in x0 until (right * image.width).toInt().coerceAtLeast(x0 + 1)) {
                sum += channel(image[x, y])
                count++
            }
        }
        return sum / count
    }

    @Test fun upperShoulderRefractsAColorBoundaryAndCenterTracksLivePage() {
        install(pattern = true, material = GlassMaterial.Clear)
        fun chroma(image: PixelMap, y: Float) =
            mean(image, .44f, y, .56f, y + .01f) { it.red - it.blue }
        val bare = capture()
        compose.runOnIdle { showGlass = true }
        val covered = capture()
        // This ray enters above the boundary and exits onto the red part of the page below.
        val bareEdge = chroma(bare, .028f)
        val glassEdge = chroma(covered, .028f)
        assertTrue("The blue field should look red through the curved shoulder ($bareEdge → $glassEdge)",
            bareEdge < -.8f && glassEdge > .025f)
        assertTrue("Central red and blue bands remain distinguishable through glass",
            chroma(covered, .33f) > .10f && chroma(covered, .69f) < -.10f)
        compose.runOnIdle { reversed = true }
        val updated = capture()
        assertTrue("Only the captured page changed, so both band colours must reverse",
            chroma(updated, .33f) < -.10f && chroma(updated, .69f) > .10f)
    }

    @Test fun clearToolbarAndMenuTransmitThePageColorWhileTintedAndHighContrastKeepMoreBacking() {
        var material by mutableStateOf(GlassMaterial.Regular)
        var dark by mutableStateOf(false)
        var tint by mutableFloatStateOf(0f)
        var contrast by mutableFloatStateOf(0f)
        compose.runOnUiThread {
            compose.activity.setContent {
                val field = if (dark) Color(0xff482e70) else Color(0xff87c0e0)
                val source = remember(field) { SolidColorBackdrop(field) }
                CompositionLocalProvider(LocalGlassTintAmount provides tint, LocalGlassContrast provides contrast) {
                    Box(Modifier.size(180.dp, 60.dp).liquidGlassSurface(source, RoundedCornerShape(25.dp), dark, material)
                        .testTag("transmission"))
                }
            }
        }
        fun chroma(): Float {
            val image = compose.onNodeWithTag("transmission").captureToImage().toPixelMap()
            val center = image[image.width / 2, image.height / 2]
            return center.blue - center.red
        }
        for (night in listOf(false, true)) for (style in listOf(GlassMaterial.Regular, GlassMaterial.Menu)) {
            compose.runOnIdle { dark = night; material = style; tint = 0f; contrast = 0f }
            val clear = chroma()
            val pageChroma = if (night) (0x70 - 0x48) / 255f else (0xe0 - 0x87) / 255f
            assertTrue("Clear $style should preserve page colour ($night, $clear)", clear > .53f * pageChroma)
            compose.runOnIdle { tint = .5f }
            val tinted = chroma()
            assertTrue("Tinted adds a visible backing", tinted < clear * .82f)
            compose.runOnIdle { tint = 1f }
            assertTrue("Full tint transmits less detail than the midpoint", chroma() < tinted * .8f)
            compose.runOnIdle { tint = 0f; contrast = 1f }
            assertTrue("High contrast takes precedence over clear", chroma() < clear * .45f)
        }
    }

    @Test fun lightMenuRetainsTheBlueOfTheSamePageSeenInSafari() {
        // Corresponding unlettered regions in the first and third Six Colors Safari screenshots.
        // Their median RGB values (50,95,189) and (184,213,252) are documented in the reference index.
        compose.runOnUiThread {
            compose.activity.setContent {
                val field = remember { SolidColorBackdrop(Color(0xff325fbd)) }
                Box(Modifier.size(180.dp, 120.dp).liquidGlassSurface(field, RoundedCornerShape(24.dp), false,
                    GlassMaterial.Menu).testTag("safari_menu"))
            }
        }
        val pixels = compose.onNodeWithTag("safari_menu").captureToImage().toPixelMap()
        val middle = pixels[pixels.width / 2, pixels.height / 2]
        android.util.Log.i("GlassOptics", "Safari blue through menu RGB = ${middle.red * 255}, ${middle.green * 255}, ${middle.blue * 255}")
        assertEquals(184f, middle.red * 255, 14f)
        assertEquals(213f, middle.green * 255, 14f)
        assertEquals(252f, middle.blue * 255, 14f)
    }

    @Test fun regularAndMenuMaterialsSoftenDetailInBothThemesWithoutAddingColor() {
        var material by mutableStateOf(GlassMaterial.Clear)
        var dark by mutableStateOf(false)
        var visible by mutableStateOf(true)
        var compact by mutableStateOf(false)
        var adaptive by mutableStateOf(false)
        lateinit var appearance: GlassAppearance
        compose.runOnUiThread {
            compose.activity.setContent {
                val source = rememberGlassBackdrop()
                appearance = rememberGlassAppearance(source, dark, allowPolarityChange = false)
                Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                    Box(Modifier.size(260.dp, 160.dp), contentAlignment = Alignment.Center) {
                        Box(source.capture(Modifier.matchParentSize()).drawBehind {
                            val band = 18.dp.toPx()
                            drawRect(Color(0xFF404040))
                            var x = 0f
                            while (x < size.width) {
                                drawRect(Color(0xFFC0C0C0), Offset(x, 0f), Size(band, size.height))
                                x += 2f * band
                            }
                        })
                        Box(Modifier.size(224.dp, 108.dp).testTag("material_samples")) {
                            if (visible) Box(Modifier.matchParentSize().liquidGlassSurface(source, RoundedCornerShape(24.dp),
                                dark, material, appearance = appearance.takeIf { adaptive }, aperture = if (!compact) null else { size, _ ->
                                    Rect(size.width * .60f, size.height * .24f, size.width * .98f, size.height * .80f)
                                }))
                        }
                    }
                }
            }
        }
        fun samples() = compose.onNodeWithTag("material_samples").captureToImage().toPixelMap()
        fun detail(style: GlassMaterial): Float {
            compose.runOnIdle { material = style }
            val pixels = samples()
            val levels = mutableListOf<Float>()
            for (x in pixels.width / 4 until pixels.width * 3 / 4) {
                val color = pixels[x, pixels.height / 2]
                assertEquals("Neutral backdrop should remain neutral", color.red, color.blue, .01f)
                levels.add(color.green)
            }
            val mean = levels.average()
            return sqrt(levels.sumOf { (it - mean) * (it - mean) } / levels.size).toFloat()
        }
        for (night in listOf(false, true)) {
            compose.runOnIdle { dark = night }
            val clear = detail(GlassMaterial.Clear)
            val regular = detail(GlassMaterial.Regular)
            val menu = detail(GlassMaterial.Menu)
            assertTrue("Contrast with dark=$night: clear=$clear regular=$regular menu=$menu",
                clear > .075f && regular < clear * .8f && menu < regular * .85f)
        }
        val fixed = detail(GlassMaterial.Regular)
        compose.runOnIdle { adaptive = true }
        var lastTarget = -1f
        compose.waitUntil(8_000) {
            if (lastTarget != appearance.targetDetail) {
                lastTarget = appearance.targetDetail
                android.util.Log.i("GlassOptics", "Stripe detail target=$lastTarget, current=${appearance.detail}")
            }
            appearance.diffusionLevel == 2
        }
        val softened = detail(GlassMaterial.Regular)
        assertTrue("Repeated stripes should receive stronger diffusion ($fixed to $softened)", softened < fixed * .95f)
        compose.runOnIdle { adaptive = false; visible = false }
        val bare = samples()
        compose.runOnIdle { visible = true; compact = true }
        val masked = samples()
        fun delta(start: Float, end: Float): Float {
            val y = bare.height / 2
            return ((bare.width * start).toInt() until (bare.width * end).toInt())
                .map { abs(bare[it, y].green - masked[it, y].green) }.average().toFloat()
        }
        assertTrue("The shader must only cover the moving aperture", delta(.20f, .35f) < .01f && delta(.70f, .85f) > .08f)
    }

    @Test fun rimFollowsTiltAndTouchBrightensTheContactPatch() {
        install(pattern = false)
        fun sideBalance(image: PixelMap): Float {
            val left = mean(image, .002f, .35f, .045f, .65f) { it.green }
            val right = mean(image, .955f, .35f, .998f, .65f) { it.green }
            return right - left
        }
        compose.runOnIdle {
            showGlass = true
            motion.tilt = Offset(-.92f, -.50f)
        }
        val litRight = sideBalance(capture())
        compose.runOnIdle { motion.tilt = Offset(.85f, -.50f) }
        val litLeft = sideBalance(capture())
        assertTrue("Opposite tilts move the stronger highlight to opposite sides ($litRight, $litLeft)",
            litRight > .005f && litLeft < -.005f)
        compose.runOnIdle { motion.tilt = Offset.Zero }
        fun contact(image: PixelMap) = mean(image, .22f, .43f, .28f, .57f) { it.green }
        fun distant(image: PixelMap) = mean(image, .72f, .43f, .78f, .57f) { it.green }
        val rest = capture()
        val lens = compose.onNodeWithTag("lens_aperture")
        lens.performTouchInput { down(Offset(center.x * .50f, center.y)) }
        val pressed = capture()
        lens.performTouchInput { up() }
        val released = capture()
        val localChange = contact(pressed) - contact(rest)
        val farChange = distant(pressed) - distant(rest)
        assertTrue("Press should brighten the touched patch more than the far side ($localChange vs $farChange)",
            localChange > farChange + .015f)
        assertEquals("The touch light must settle after release", contact(rest), contact(released), .01f)
    }

    @Test fun zeroAnimationScaleDisablesTiltAndElasticityWhileTheChildReceivesItsClick() {
        lateinit var touch: GlassTouch
        lateinit var motionState: GlassMotion
        var clicks = 0
        compose.runOnUiThread {
            durationScale.scaleFactor = 0f
            compose.activity.setContent {
                ProvideGlassMotion(enabled = true) {
                    motionState = LocalGlassMotion.current
                    touch = rememberGlassTouch()
                    Box(Modifier.size(96.dp).testTag("control").glassTouch(touch).clickable { clicks++ })
                }
            }
        }
        val control = compose.onNodeWithTag("control")
        control.performTouchInput { down(center) }
        compose.runOnIdle {
            assertTrue(!motionState.motionEnabled)
            assertEquals(Offset.Zero, motionState.tilt)
            assertTrue("A reduced-motion press still lights up", touch.pressure > 0f)
            assertEquals(Offset.Zero, touch.pull)
        }
        control.performTouchInput { up() }
        compose.runOnIdle {
            assertEquals(1, clicks)
            assertEquals(0f, touch.pressure, 0f)
        }
    }

    @OptIn(ExperimentalMaterial3Api::class)
    @Test fun insetSheetRefractsAtTheVisibleBottomEdgeDuringAnUnfinishedDrag() {
        lateinit var sheet: SheetState
        var open by mutableStateOf(false)
        compose.runOnUiThread {
            compose.activity.setContent {
                val page = rememberGlassBackdrop()
                Box(page.capture(Modifier.fillMaxSize().testTag("source_window")).drawBehind {
                    drawRect(Color.Red)
                    val band = 25.dp.toPx()
                    drawRect(Color.Blue, Offset(0f, size.height - band), Size(size.width, band))
                })
                if (open) CompositionLocalProvider(LocalGlassPage provides page, LocalLiquidGlassDark provides false) {
                    sheet = rememberModalBottomSheetState()
                    AppBottomSheet(onDismissRequest = { open = false }, sheetState = sheet) {
                        MatchBottomSheetSystemBars()
                        Box(Modifier.fillMaxWidth().height(64.dp).testTag("sheet_drag"))
                        Box(Modifier.fillMaxSize())
                    }
                }
            }
        }
        val density = compose.activity.resources.displayMetrics.density
        fun lowerShoulder(image: PixelMap): Float {
            // The visible glass ends 8dp above the window bottom. The probe is 3–4dp
            // inside the bottom shoulder, over the blue band; inward refraction reaches red.
            return mean(image, .27f, 1f - 12f * density / image.height,
                .33f, 1f - 11f * density / image.height) { it.red - it.blue }
        }
        val bare = lowerShoulder(compose.onNodeWithTag("source_window").captureToImage().toPixelMap())
        assertTrue("The underlying lower band is blue ($bare)", bare < -.85f)
        compose.runOnIdle { open = true }
        val half = compose.runOnIdle { sheet.requireOffset() }
        fun assertRedAtRim(phase: String) {
            val sample = lowerShoulder(compose.onNode(isDialog()).captureToImage().toPixelMap())
            assertTrue("$phase should bend a ray from the blue band onto the red field ($sample)", sample > .025f)
        }
        assertRedAtRim("Half sheet")
        val handle = compose.onNodeWithTag("sheet_drag")
        handle.performTouchInput {
            down(center)
            moveBy(Offset(0f, 20f * density), delayMillis = 160)
            moveBy(Offset(0f, 28f * density), delayMillis = 160)
        }
        compose.runOnIdle { assertTrue("The sheet moved while held", sheet.requireOffset() > half + 12f * density) }
        assertRedAtRim("Dragged sheet")
        handle.performTouchInput { cancel() }
    }

    @OptIn(ExperimentalMaterial3Api::class)
    @Test fun nativeHalfSheetSeesThePageInTheOtherWindowAndGainsOpacityAsItExpands() {
        lateinit var sheet: SheetState
        lateinit var scope: CoroutineScope
        compose.runOnUiThread {
            compose.activity.setContent {
                MaterialTheme {
                    val page = rememberGlassBackdrop()
                    Box(page.capture(Modifier.fillMaxSize()).drawBehind {
                        drawRect(if (reversed) Color.Blue else Color.Red)
                    })
                    CompositionLocalProvider(LocalGlassPage provides page, LocalLiquidGlassDark provides false) {
                        sheet = rememberModalBottomSheetState()
                        scope = rememberCoroutineScope()
                        AppBottomSheet(onDismissRequest = {}, sheetState = sheet) {
                            Box(Modifier.fillMaxWidth().height(60.dp).testTag("sheet_surface"))
                            Box(Modifier.fillMaxSize())
                        }
                    }
                }
            }
        }
        fun probe(): Float {
            val pixels = compose.onNodeWithTag("sheet_surface").captureToImage().toPixelMap()
            return mean(pixels, .4f, .4f, .6f, .6f) { it.red - it.blue }
        }
        compose.runOnIdle { assertEquals(SheetValue.PartiallyExpanded, sheet.currentValue) }
        val red = probe()
        compose.runOnIdle { reversed = true }
        val blue = probe()
        assertTrue("The native half sheet must sample the live Activity behind its dialog ($red, $blue)",
            red > .08f && blue < -.08f)
        compose.runOnIdle { scope.launch { sheet.expand() } }
        compose.waitForIdle()
        compose.runOnIdle { assertEquals(SheetValue.Expanded, sheet.currentValue) }
        val expanded = probe()
        compose.runOnIdle { reversed = false }
        assertEquals("The fully expanded reading surface should be opaque", expanded, probe(), .02f)
    }
}
