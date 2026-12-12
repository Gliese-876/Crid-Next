package cn.crid.next.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.GraphicsLayerScope
import androidx.compose.ui.graphics.PixelMap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import com.kyant.backdrop.Backdrop
import java.util.concurrent.atomic.AtomicBoolean
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import kotlin.math.roundToInt
import kotlin.math.abs
import kotlin.math.hypot
import org.junit.Rule
import org.junit.Test

class GlassNavigationInstrumentedTest {
    @get:Rule val compose = createComposeRule()
    private val tabs = listOf("today" to "Today", "week" to "Timetable", "plans" to "Plans", "settings" to "Settings")
    private val visits = mutableListOf<String>()

    @Test fun restingSettingsFillLeavesTheSurroundingTrayUnshadedInLightAndDark() {
        var dark by mutableStateOf(false)
        compose.setContent {
            val field = if (dark) Color(0xff262629) else Color(0xffededed)
            val page = remember(field) { SolidColorBackdrop(field) }
            var selected by remember { mutableStateOf("settings") }
            Box(Modifier.fillMaxSize().background(field)) {
                CridBottomNavigation(tabs, selected, { tabs.indexOfFirst { it.first == selected }.toFloat() },
                    { selected = it }, Modifier.align(Alignment.BottomCenter), page, dark = dark)
            }
        }
        val bar = compose.onNodeWithTag("bottom_navigation")
        for (night in listOf(false, true)) {
            compose.runOnIdle { dark = night }
            compose.onNodeWithTag("nav_settings").performClick()
            val origin = bar.fetchSemanticsNode().boundsInRoot.topLeft
            val lens = compose.onNodeWithTag("bottom_navigation_indicator", true).fetchSemanticsNode().boundsInRoot.translate(-origin)
            val selected = bar.captureToImage().toPixelMap()
            compose.onNodeWithTag("nav_week").performClick()
            val bare = bar.captureToImage().toPixelMap()
            val cx = lens.center.x
            val cy = lens.center.y
            val radius = minOf(lens.width, lens.height) / 2f
            // Estimate the overlay from an unlettered part of the fill and then
            // check the near-edge pixels independently. A bevel or inset shadow
            // deviates from that uniform source-over relationship.
            val sampleX = (lens.left + lens.width * .18f).roundToInt()
            val sampleY = cy.roundToInt()
            val ground = bare[sampleX, sampleY].green
            val tint = if (night) 1f else 0f
            val fillAlpha = (selected[sampleX, sampleY].green - ground) / (tint - ground)
            var outside = 0f
            var inside = 0f
            var interiorSamples = 0
            var exteriorSamples = 0
            for (y in 0 until bare.height) for (x in 0 until bare.width) {
                val dx = abs(x + .5f - cx) - lens.width / 2f + radius
                val dy = abs(y + .5f - cy) - lens.height / 2f + radius
                val edge = hypot(maxOf(dx, 0f), maxOf(dy, 0f)) + minOf(maxOf(dx, dy), 0f) - radius
                val under = bare[x, y].green
                val over = selected[x, y].green
                if (edge in 1.5f..radius * .35f) {
                    exteriorSamples++
                    outside = maxOf(outside, abs(over - under))
                } else if (edge in -radius * .18f..-1.5f && abs(x - cx) > lens.width * .32f) {
                    interiorSamples++
                    inside = maxOf(inside, abs(over - (under + fillAlpha * (tint - under))))
                }
            }
            android.util.Log.i("GlassNavigationTest", "Resting dark=$night: fill=$fillAlpha, interior deviation=$inside, exterior change=$outside")
            val expectedAlpha = if (night) .14f else .07f
            assertEquals("The neutral selection should transmit the tray colour", expectedAlpha, fillAlpha, .02f)
            assertTrue(interiorSamples > 40 && exteriorSamples > 40)
            assertTrue("No separate rim inside the resting fill ($inside)", inside <= .016f)
            assertTrue("The resting selection must cast no shadow onto the tray ($outside)", outside <= .008f)
        }
    }

    @Test fun liftedOpticalContrastFadesBackIntoTheFlatSelectionOnRelease() {
        compose.setContent {
            val touch = rememberGlassTouch()
            val source = remember { SolidColorBackdrop(Color.Red) }
            Box(Modifier.size(180.dp, 120.dp).background(Color.DarkGray).testTag("fading_lens")
                .glassTouch(touch, deform = false), contentAlignment = Alignment.Center) {
                GlassTabSelectionLayers(Modifier.size(84.dp, 54.dp), source.takeIf { touch.pressure > .003f },
                    false, { 1f }, touch, { 0f }, { touch.pressure.coerceIn(0f, 1f) }, { 0f })
            }
        }
        val control = compose.onNodeWithTag("fading_lens")
        fun chroma(): Float {
            val p = control.captureToImage().toPixelMap()
            val centre = p[p.width / 2, p.height / 2]
            return centre.red - centre.blue
        }
        val rest = chroma()
        control.performTouchInput { down(center) }
        val lifted = chroma()
        assertTrue(lifted > rest + .3f)
        compose.mainClock.autoAdvance = false
        try {
            control.performTouchInput { up() }
            val release = (1..5).map { compose.mainClock.advanceTimeBy(32); chroma() }
            assertTrue("The optical pass should fade before returning to rest ($release)",
                release.any { it > rest + .06f && it < lifted - .06f })
            compose.mainClock.advanceTimeBy(1_200)
            assertEquals(rest, chroma(), .008f)
        } finally {
            compose.mainClock.autoAdvance = true
        }
    }

    @Test fun stationaryPressLiftsThePhysicalLensInBothAxesAndReleasesBackToSize() {
        compose.setContent {
            val touch = rememberGlassTouch()
            val scene = remember { SolidColorBackdrop(Color.White) }
            Box(Modifier.size(180.dp, 120.dp).background(Color.Gray).testTag("silhouette")
                .glassTouch(touch, deform = false), contentAlignment = Alignment.Center) {
                GlassTabSelectionLayers(Modifier.size(84.dp, 54.dp), scene.takeIf { touch.pressure > .003f },
                    false, { 0f }, touch, { 0f }, { touch.pressure.coerceIn(0f, 1f) }, { 0f })
            }
        }
        // A grey field makes both the neutral resting tint and the raised white lens visible.
        // Measure the half-contrast contour so that tint strength does not change the ruler.
        fun axes(): Pair<Int, Int> {
            val pixels = compose.onNodeWithTag("silhouette").captureToImage().toPixelMap()
            val paper = pixels[0, 0].green
            val contrast = pixels[pixels.width / 2, pixels.height / 2].green - paper
            assertTrue("The selected contour should be visible on neutral paper", abs(contrast) > .025f)
            fun inside(x: Int, y: Int) = (pixels[x, y].green - paper) / contrast > .5f
            val xs = (0 until pixels.width).filter { inside(it, pixels.height / 2) }
            val ys = (0 until pixels.height).filter { inside(pixels.width / 2, it) }
            return (xs.last() - xs.first() + 1) to (ys.last() - ys.first() + 1)
        }
        val rest = axes()
        val control = compose.onNodeWithTag("silhouette")
        control.performTouchInput { down(center) }
        val held = axes()
        control.performTouchInput { up() }
        val returned = axes()
        android.util.Log.i("GlassNavigationTest", "Resting/held/returned capsule width × height: $rest, $held, $returned")
        assertTrue("Stationary lens width: $rest → $held", held.first.toFloat() / rest.first in 1.20f..1.28f)
        assertTrue("Stationary lens height: $rest → $held", held.second.toFloat() / rest.second in 1.26f..1.37f)
        assertEquals(rest, returned)
    }

    @Test fun stationaryEndCapExtendsPastTheTrayAndTransmitsTheLivePageWithoutScalingInk() {
        var edge by mutableStateOf(0f)
        var exterior by mutableStateOf(Color.Red)
        val sampledByLens = AtomicBoolean()
        compose.setContent {
            val scene = rememberGlassBackdrop()
            val observed = remember(scene) { object : Backdrop by scene {
                override fun DrawScope.drawBackdrop(density: Density, coordinates: LayoutCoordinates?, layerBlock: (GraphicsLayerScope.() -> Unit)?) {
                    val width = coordinates?.size?.width ?: 0
                    if (width > 0 && width < 128.dp.toPx()) sampledByLens.set(true)
                    with(scene) { drawBackdrop(density, coordinates, layerBlock) }
                }
            } }
            Box(Modifier.fillMaxSize().testTag("lift_window")) {
                Box(scene.capture(Modifier.matchParentSize()).drawBehind {
                    drawRect(Color.LightGray)
                    drawRect(exterior, size = Size(edge, size.height))
                })
                CridBottomNavigation(tabs, "today", { 0f }, {}, Modifier.align(Alignment.BottomCenter), observed)
            }
        }
        val window = compose.onNodeWithTag("lift_window")
        val bar = compose.onNodeWithTag("bottom_navigation")
        val barBounds = bar.fetchSemanticsNode().boundsInRoot
        val windowOrigin = window.fetchSemanticsNode().boundsInRoot.topLeft
        compose.runOnIdle { edge = barBounds.left - windowOrigin.x }
        fun iconWidth(): Int {
            val ink = compose.onNodeWithTag("nav_icon_today", true).captureToImage().toPixelMap()
            val xs = (0 until ink.width).filter { x -> (0 until ink.height).any { y -> ink[x, y].green < .42f } }
            return xs.last() - xs.first() + 1
        }
        val restInk = iconWidth()
        val start = centerInBar("today")
        bar.performTouchInput { down(start) }
        val heldInk = iconWidth()
        val lens = compose.onNodeWithTag("bottom_navigation_indicator", true).fetchSemanticsNode().boundsInRoot
        assertTrue("Held first tab should project beyond the tray ($lens vs $barBounds)", lens.left < barBounds.left - 1f)
        // Rays at the outer rim see the adjacent page. Farther into the shoulder
        // the refracted ray lands inside the tray even when the pixel itself is outside.
        val firstX = kotlin.math.ceil(lens.left - windowOrigin.x).toInt() + 1
        val lastX = minOf(firstX + 2, (barBounds.left - windowOrigin.x).toInt() - 1)
        val y = (lens.center.y - windowOrigin.y).roundToInt()
        fun capChroma(): List<Float> {
            val frame = window.captureToImage().toPixelMap()
            return (firstX..lastX).map { x ->
                (y - 2..y + 2).map { frame[x, it].red - frame[x, it].blue }.average().toFloat()
            }
        }
        val red = capChroma()
        compose.runOnIdle { exterior = Color.Blue }
        val blue = capChroma()
        bar.performTouchInput { cancel() }
        android.util.Log.i("GlassNavigationTest", "Stationary ink: $restInk → $heldInk, outside cap red/blue: $red/$blue")
        assertTrue("The lens itself must sample the page behind the tray", sampledByLens.get())
        assertTrue("Outer cap should transmit content beyond the tray ($red vs $blue)",
            red.zip(blue).any { (r, b) -> r - b > .06f })
        assertEquals(restInk.toFloat(), heldInk.toFloat(), 1f)
    }

    private fun install(direction: LayoutDirection, minimized: Boolean = false, fontScale: Float = 1f,
                        field: Color = Color.LightGray, motionEnabled: Boolean = true, contrast: Float = 0f,
                        minimizeRequest: () -> Boolean = { minimized }) {
        compose.setContent {
            MaterialTheme {
                val density = LocalDensity.current
                CompositionLocalProvider(LocalLayoutDirection provides direction,
                    LocalGlassMotion provides remember(motionEnabled) { GlassMotion(motionEnabled) },
                    LocalGlassContrast provides contrast,
                    LocalDensity provides Density(density.density, fontScale)) {
                    var selected by remember { mutableStateOf("today") }
                    val scene = rememberGlassBackdrop()
                    Box(Modifier.fillMaxSize()) {
                        Box(scene.capture(Modifier.matchParentSize()).background(field))
                        CridBottomNavigation(tabs, selected, { tabs.indexOfFirst { it.first == selected }.toFloat() },
                            { route -> visits += route; selected = route },
                            Modifier.align(Alignment.BottomCenter), scene, minimized = minimizeRequest())
                    }
                }
            }
        }
        compose.waitForIdle()
    }

    @Test fun reducedMotionPreservesTheLargeTextHitTargetsWithoutLifting() = checkComfortPress(false, 0f)

    @Test fun highContrastKeepsTheLargeTextSelectionStableAndDraggable() = checkComfortPress(true, 1f)

    private fun checkComfortPress(motion: Boolean, contrast: Float) {
        install(LayoutDirection.Rtl, fontScale = 1.6f, motionEnabled = motion, contrast = contrast)
        val indicator = compose.onNodeWithTag("bottom_navigation_indicator", true)
        val bar = compose.onNodeWithTag("bottom_navigation")
        val rest = indicator.fetchSemanticsNode().boundsInRoot
        val start = centerInBar("today")
        bar.performTouchInput { down(start) }
        assertEquals(rest, indicator.fetchSemanticsNode().boundsInRoot)
        val end = centerInBar("week")
        bar.performTouchInput { moveTo(end, delayMillis = 150); up() }
        compose.onNodeWithTag("nav_week").assertIsSelected()
        assertEquals(1, visits.size)
    }

    @Test fun minimizedBarExpandsBeforeSwitchingTabsAndRetainsItsFootprint() {
        install(LayoutDirection.Rtl, minimized = true)
        val bar = compose.onNodeWithTag("bottom_navigation")
        val compact = compose.onNodeWithTag("compact_navigation")
        val initial = bar.fetchSemanticsNode().boundsInRoot
        val capsule = compact.fetchSemanticsNode().boundsInRoot
        assertEquals(initial.right, capsule.right, 2f)
        org.junit.Assert.assertTrue(capsule.width >= 48f * compose.density.density)
        compact.performClick()
        compose.onNodeWithTag("nav_settings").assertExists().performClick().assertIsSelected()
        assertEquals(initial.height, bar.fetchSemanticsNode().boundsInRoot.height, 2f)
        compose.runOnIdle { assertEquals(listOf("settings"), visits) }
    }

    @Test fun largeTextKeepsEveryDestinationVisibleAfterMinimizeRequest() {
        install(LayoutDirection.Ltr, minimized = true, fontScale = 1.6f)
        compose.onNodeWithTag("compact_navigation").assertDoesNotExist()
        tabs.forEach { compose.onNodeWithTag("nav_${it.first}").assertIsDisplayed() }
    }

    @Test fun shrinkingApertureKeepsTheLeadingGlassAndShowsTheBarePageAtTheTrailingEdge() {
        val compact = mutableStateOf(false)
        install(LayoutDirection.Rtl, field = Color.Red) { compact.value }
        val bar = compose.onNodeWithTag("bottom_navigation")
        fun differenceFromRed(image: PixelMap, x: Float): Float {
            val cx = (image.width * x).roundToInt()
            val cy = (image.height * .55f).roundToInt()
            return (cx - 2..cx + 2).map {
                val color = image[it, cy]
                maxOf(1f - color.red, color.green, color.blue)
            }.average().toFloat()
        }
        val full = bar.captureToImage().toPixelMap()
        compose.mainClock.autoAdvance = false
        try {
            compose.runOnIdle { compact.value = true }
            compose.mainClock.advanceTimeBy(112)
            val moving = bar.captureToImage().toPixelMap()
            val bare = differenceFromRed(moving, .18f)
            val glass = differenceFromRed(moving, .78f)
            assertTrue("The tinted glass should move off the trailing red field ($bare, $glass)",
                bare < .025f && differenceFromRed(full, .18f) > bare + .1f && glass > bare + .1f)
        } finally {
            compose.mainClock.autoAdvance = true
        }
    }

    private fun centerInBar(route: String): Offset {
        val bar = compose.onNodeWithTag("bottom_navigation").fetchSemanticsNode().boundsInRoot
        val tab = compose.onNodeWithTag("nav_$route").fetchSemanticsNode().boundsInRoot
        return tab.center - bar.topLeft
    }

    @Test fun dragMovesTheLensBeforeReleaseAndCommitsOnlyTheFinalTab() {
        install(LayoutDirection.Ltr)
        val today = centerInBar("today")
        val plans = centerInBar("plans")
        val week = centerInBar("week")
        val bar = compose.onNodeWithTag("bottom_navigation")
        bar.performTouchInput {
            down(today)
            moveTo(plans, delayMillis = 120)
        }
        val expected = compose.onNodeWithTag("nav_plans").fetchSemanticsNode().boundsInRoot.center.x
        val lens = compose.onNodeWithTag("bottom_navigation_indicator", useUnmergedTree = true)
            .fetchSemanticsNode().boundsInRoot
        assertEquals(expected, lens.center.x, 2f)
        compose.runOnIdle { assertEquals(emptyList<String>(), visits) }
        bar.performTouchInput {
            moveTo(week, delayMillis = 100)
            up()
        }
        compose.onNodeWithTag("nav_week").assertIsSelected()
        compose.runOnIdle { assertEquals(listOf("week"), visits) }
    }

    @Test fun heldLensMagnifiesTheActualIconAndLabelOnlyInsideItsFootprint() {
        install(LayoutDirection.Ltr)
        val bar = compose.onNodeWithTag("bottom_navigation")
        val origin = bar.fetchSemanticsNode().boundsInRoot.topLeft
        fun bounds(node: SemanticsNodeInteraction) = node.fetchSemanticsNode().boundsInRoot.translate(-origin)
        val weekIcon = bounds(compose.onNodeWithTag("nav_icon_week", useUnmergedTree = true))
        val label = bounds(compose.onNodeWithText("Timetable", useUnmergedTree = true))
        val distantIcon = bounds(compose.onNodeWithTag("nav_icon_settings", useUnmergedTree = true))
        // Measure dark strokes across the middle scanlines, away from the glass rim.
        fun inkWidth(image: PixelMap, rect: Rect): Int {
            val left = (rect.left - rect.width * .15f).roundToInt().coerceAtLeast(0)
            val right = (rect.right + rect.width * .15f).roundToInt().coerceAtMost(image.width)
            val top = (rect.top + rect.height * .25f).roundToInt()
            val bottom = (rect.top + rect.height * .77f).roundToInt()
            val ink = (left until right).filter { x ->
                (top until bottom).any { y -> image[x, y].green < .45f }
            }
            return if (ink.isEmpty()) 0 else ink.last() - ink.first() + 1
        }
        val resting = bar.captureToImage().toPixelMap()
        val start = centerInBar("today")
        val end = centerInBar("week")
        bar.performTouchInput { down(start); moveTo(end, delayMillis = 120) }
        val lifted = bar.captureToImage().toPixelMap()
        bar.performTouchInput { cancel() }
        val widths = listOf(weekIcon, label, distantIcon).map { inkWidth(resting, it) to inkWidth(lifted, it) }
        android.util.Log.i("GlassNavigationTest", "Resting/held ink widths in px: icon, label, distant icon = $widths")
        assertTrue("The icon and label should expand under the lens (resting/held widths: $widths)",
            widths.take(2).all { (before, after) -> before > 0 && after > before * 1.035f })
        assertEquals(widths.last().first, widths.last().second)
    }

    @Test fun mirroredTabsUseThePhysicalReleasePointAndRemainClickable() {
        install(LayoutDirection.Rtl)
        val start = centerInBar("today")
        val end = centerInBar("settings")
        compose.onNodeWithTag("bottom_navigation").performTouchInput {
            down(start)
            moveTo(end, delayMillis = 90)
            up()
        }
        compose.onNodeWithTag("nav_settings").assertIsSelected()
        compose.onNodeWithTag("nav_week").performClick().assertIsSelected()
        compose.onNodeWithTag("nav_plans").performTouchInput { click() }
        compose.onNodeWithTag("nav_plans").assertIsSelected()
        compose.runOnIdle { assertEquals(listOf("settings", "week", "plans"), visits) }
    }

    @Test fun interruptionAndReleaseOutsideTheTrayRestoreTheSelectedTab() {
        install(LayoutDirection.Ltr)
        val week = centerInBar("week")
        val plans = centerInBar("plans")
        val bar = compose.onNodeWithTag("bottom_navigation")
        bar.performTouchInput {
            down(week)
            moveTo(plans, delayMillis = 100)
            cancel()
        }
        bar.performTouchInput {
            down(week)
            moveTo(plans, delayMillis = 100)
            moveTo(Offset(plans.x, -height.toFloat()), delayMillis = 50)
            up()
        }
        compose.onNodeWithTag("nav_today").assertIsSelected()
        compose.runOnIdle { assertEquals(emptyList<String>(), visits) }
    }

    private fun installSwitch(direction: LayoutDirection, enabled: Boolean = true) {
        compose.setContent {
            var checked by remember { mutableStateOf(false) }
            MaterialTheme {
                CompositionLocalProvider(LocalLiquidGlassDark provides false, LocalLayoutDirection provides direction) {
                    SwitchRow("Class reminders", "Remind me before class", checked, enabled,
                        modifier = Modifier.testTag("switch_row")) {
                        visits += it.toString()
                        checked = it
                    }
                }
            }
        }
    }

    @Test fun switchScrubbingCommitsOnceAndTheRowOwnsTheOnlyAccessibilityAction() {
        installSwitch(LayoutDirection.Rtl)
        val track = compose.onNodeWithTag("glass_switch_track", useUnmergedTree = true)
        compose.onAllNodes(hasClickAction()).assertCountEquals(1)
        track.performTouchInput {
            down(Offset(width * .8f, centerY))
            moveTo(Offset(width * .2f, centerY), delayMillis = 150)
        }
        compose.onNodeWithTag("switch_row").assertIsOff()
        track.performTouchInput { up() }
        compose.onNodeWithTag("switch_row").assertIsOn()
        track.performTouchInput {
            down(Offset(width * .2f, centerY))
            moveTo(Offset(width * .8f, centerY), delayMillis = 150)
            cancel()
        }
        compose.onNodeWithTag("switch_row").assertIsOn().performClick().assertIsOff()
        compose.runOnIdle { assertEquals(listOf("true", "false"), visits) }
    }

    @Test fun aDisabledSwitchIgnoresTouch() {
        installSwitch(LayoutDirection.Ltr, enabled = false)
        compose.onNodeWithTag("glass_switch_track", useUnmergedTree = true).performTouchInput { click() }
        compose.onNodeWithTag("switch_row").assertIsNotEnabled().assertIsOff()
        compose.runOnIdle { assertEquals(emptyList<String>(), visits) }
    }
}
