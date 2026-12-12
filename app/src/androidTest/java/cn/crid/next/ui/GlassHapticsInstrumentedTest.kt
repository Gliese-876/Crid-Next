package cn.crid.next.ui

import android.util.Log
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.PagerState
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedback
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.LayoutDirection
import androidx.core.view.HapticFeedbackConstantsCompat
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import kotlin.math.abs

/** Observe the actual Compose-to-platform dispatch, with gesture and animation time under test control. */
class GlassHapticsInstrumentedTest {
    @get:Rule val compose = createComposeRule(effectContext = object : MotionDurationScale {
        override val scaleFactor = 1f
    })

    private data class Pulse(val kind: Any, val frameTime: Long, val selected: Int)
    private val pickupKind = HapticFeedbackConstantsCompat.GESTURE_START
    private val pulses = mutableListOf<Pulse>()
    private var selected by mutableIntStateOf(0)
    private var enabled by mutableStateOf(true)
    private var preference by mutableStateOf(true)
    private var animated by mutableStateOf(true)

    private fun install(content: @Composable () -> Unit) {
        val sink = object : HapticFeedback {
            override fun performHapticFeedback(hapticFeedbackType: HapticFeedbackType) {
                pulses += Pulse(hapticFeedbackType, compose.mainClock.currentTime, selected)
            }
        }
        compose.setContent {
            MaterialTheme {
                CompositionLocalProvider(LocalButtonHapticsEnabled provides preference, LocalHapticFeedback provides sink,
                    LocalGlassViewHaptic provides { _, effect -> pulses += Pulse(effect, compose.mainClock.currentTime, selected) },
                    LocalGlassMotion provides remember(animated) { GlassMotion(animated) }, LocalLiquidGlassDark provides false) {
                    content()
                }
            }
        }
        compose.mainClock.autoAdvance = false
    }

    private fun activate(tag: String) = compose.onNodeWithTag(tag).performSemanticsAction(SemanticsActions.OnClick)

    @Test fun switchCommitProducesOneDirectionalPulseAndIgnoresPreviewCancelAndExternalUpdates() {
        install {
            SwitchRow("Switch", "Description", selected == 1, enabled, Modifier.testTag("row")) { selected = if (it) 1 else 0 }
        }
        val knob = compose.onNodeWithTag("glass_switch_track", useUnmergedTree = true)
        knob.performTouchInput {
            down(Offset(width * .2f, centerY))
            moveTo(Offset(width * .85f, centerY), delayMillis = 120)
        }
        compose.mainClock.advanceTimeBy(96)
        compose.runOnIdle { assertTrue(pulses.isEmpty()); assertEquals(0, selected) }
        val releaseFrame = compose.mainClock.currentTime
        knob.performTouchInput { up() }
        compose.runOnIdle { assertEquals(listOf(Pulse(HapticFeedbackType.ToggleOn, releaseFrame, 1)), pulses) }
        // Publish the new accessibility action before activating it. The paused UI
        // clock still exposes the previous "switch on" action until that frame.
        compose.mainClock.advanceTimeByFrame()
        compose.onNodeWithTag("row").assertIsOn()
        activate("row")
        compose.runOnIdle { assertEquals(HapticFeedbackType.ToggleOff, pulses.last().kind); assertEquals(0, pulses.last().selected) }
        knob.performTouchInput {
            down(Offset(width * .2f, centerY))
            moveTo(Offset(width * .85f, centerY), delayMillis = 100)
            cancel()
        }
        knob.performTouchInput {
            down(center)
            moveTo(Offset(width * 1.5f, centerY), delayMillis = 120)
            up()
        }
        compose.runOnIdle { enabled = false }
        compose.mainClock.advanceTimeByFrame()
        knob.performTouchInput { click(center) }
        compose.runOnIdle { enabled = true; preference = false; selected = 1 }
        compose.mainClock.advanceTimeBy(800)
        activate("row")
        compose.runOnIdle { assertEquals(0, selected); assertEquals(2, pulses.size) }
    }

    @Test fun segmentedChoiceTicksDuringScrubbingAndKeepsKeyboardFeedbackAtTheVisualDetent() {
        val options = listOf(GlassSegment(0, "A", tag = "a"), GlassSegment(1, "B", tag = "b"),
            GlassSegment(2, "C", tag = "c"))
        install { GlassSegmentedControl(options, selected, { selected = it }, AppSurfaceRole.Raised) }
        activate("c")
        compose.mainClock.advanceTimeByFrame()
        compose.runOnIdle { assertEquals(2, selected); assertTrue(pulses.isEmpty()) }
        val retargetFrame = compose.mainClock.currentTime
        activate("b")
        compose.mainClock.advanceTimeBy(900)
        compose.runOnIdle {
            assertEquals(1, pulses.size)
            assertEquals(HapticFeedbackType.SegmentTick, pulses.single().kind)
            assertEquals(1, pulses.single().selected)
            assertTrue(pulses.single().frameTime > retargetFrame)
            Log.i("GlassHaptics", "Segment retarget to B: tick after ${pulses.single().frameTime - retargetFrame} ms")
        }
        val track = compose.onNodeWithTag("glass_segment_track")
        track.performTouchInput {
            down(center)
            moveTo(Offset(width / 6f, centerY), delayMillis = 160)
        }
        compose.mainClock.advanceTimeBy(96)
        compose.runOnIdle {
            assertEquals(1, selected)
            assertEquals(2, pulses.size)
            assertEquals(1, pulses.last().selected)
            assertEquals(HapticFeedbackType.SegmentTick, pulses.last().kind)
        }
        track.performTouchInput { up() }
        compose.runOnIdle { assertEquals(0, selected); assertEquals(2, pulses.size) }
        activate("a") // A reselect keeps its accessibility action, without another detent.
        track.performTouchInput {
            down(Offset(width/6f, centerY)); moveTo(Offset(width*5f/6f, centerY), delayMillis = 120); cancel()
        }
        compose.mainClock.advanceTimeBy(600)
        compose.runOnIdle { assertEquals(0, selected); assertEquals(4, pulses.size) }
        activate("c")
        compose.runOnIdle { preference = false }
        compose.mainClock.advanceTimeBy(650)
        activate("a")
        compose.runOnIdle { preference = true }
        compose.mainClock.advanceTimeBy(650)
        compose.runOnIdle { assertEquals("Opt-out before arrival and opt-in after commit both stay quiet", 4, pulses.size) }
    }

    @Test fun draggingThroughMenuOptionsSkipsDisabledRowsAndDoesNotRepeatOnRelease() {
        val options = listOf(OverflowOption(0, "First", "edit", "first"), OverflowOption(1, "Disabled", "edit", "disabled", false),
            OverflowOption(2, "Third", "import", "third"), OverflowOption(3, "Last", "export", "last"))
        install {
            Box(Modifier.testTag("choices")) { OverflowMenuOptions(options, canScrub = true) { selected = it } }
        }
        val menu = compose.onNodeWithTag("choices")
        val origin = menu.fetchSemanticsNode().boundsInRoot.topLeft
        fun point(tag: String) = compose.onNodeWithTag(tag).fetchSemanticsNode().boundsInRoot.center - origin
        val first = point("first")
        val last = point("last")
        val third = point("third")
        menu.performTouchInput { down(first); moveTo(last, delayMillis = 12); moveTo(third, delayMillis = 12) }
        compose.runOnIdle { assertEquals(List(3) { HapticFeedbackType.SegmentTick }, pulses.map { it.kind }); assertEquals(0, selected) }
        menu.performTouchInput { up() }
        compose.runOnIdle { assertEquals(3, pulses.size); assertEquals(2, selected); preference = false }
        compose.mainClock.advanceTimeByFrame()
        menu.performTouchInput { down(last); moveTo(first); up() }
        compose.runOnIdle { assertEquals(0, selected); assertEquals(3, pulses.size) }
    }

    @Test fun wrappedChoicesTickOnReentryAndTheRailTicksForSkippedRows() {
        var rail by mutableStateOf(false)
        val choices = listOf(GlassSegment(0, "One", tag = "first"), GlassSegment(1, "Two", tag = "second"),
            GlassSegment(2, "Material Design Expressive", tag = "third"))
        install {
            Box(Modifier.width(230.dp).testTag("choices")) {
                if (rail) GlassSideNavigation(choices.map { it.tag!! to it.label }, choices[selected].tag!!,
                    { selected.toFloat() }, expanded = true, dark = false,
                    onNavigate = { tag -> selected = choices.indexOfFirst { it.tag == tag } })
                else GlassSegmentedControl(choices, selected, { selected = it }, AppSurfaceRole.Raised)
            }
        }
        val group = compose.onNodeWithTag("choices")
        fun point(tag: String) = compose.onNodeWithTag(tag).fetchSemanticsNode().boundsInRoot.center -
            group.fetchSemanticsNode().boundsInRoot.topLeft
        compose.onNodeWithTag("glass_segment_track").assertDoesNotExist()
        val a = point("first")
        val b = point("second")
        group.performTouchInput { down(a); moveTo(b); moveTo(a); moveTo(b) }
        compose.runOnIdle { assertEquals(3, pulses.size); assertEquals(0, selected) }
        group.performTouchInput { up() }
        compose.runOnIdle { assertEquals(1, selected); assertEquals(3, pulses.size); rail = true }
        compose.mainClock.advanceTimeByFrame()
        val first = point("nav_first")
        val third = point("nav_third")
        group.performTouchInput { down(first); moveTo(third, delayMillis = 12) }
        compose.runOnIdle { assertEquals(5, pulses.size); assertEquals(1, selected) }
        group.performTouchInput { up() }
        compose.runOnIdle { assertEquals(2, selected); assertEquals(5, pulses.size) }
    }

    @Test fun draggingThePageTicksWhileHeldButProgrammaticNavigationRemainsSilent() {
        lateinit var pager: PagerState
        lateinit var scope: CoroutineScope
        install {
            pager = rememberPagerState { 3 }
            scope = rememberCoroutineScope()
            GlassPageDragHaptics(pager)
            HorizontalPager(pager, Modifier.fillMaxWidth().testTag("pages")) { Box(Modifier.size(180.dp)) }
        }
        val pages = compose.onNodeWithTag("pages")
        pages.performTouchInput {
            down(Offset(width * .90f, centerY))
            moveTo(Offset(width * .70f, centerY), delayMillis = 75)
            moveTo(Offset(width * .12f, centerY), delayMillis = 150)
        }
        compose.mainClock.advanceTimeBy(48)
        compose.runOnIdle { assertEquals(1, pager.currentPage); assertEquals(listOf(HapticFeedbackType.SegmentTick), pulses.map { it.kind }) }
        pages.performTouchInput { up() }
        compose.mainClock.advanceTimeBy(800)
        compose.runOnIdle { scope.launch { pager.scrollToPage(2) } }
        compose.mainClock.advanceTimeBy(100)
        compose.runOnIdle { assertEquals(2, pager.currentPage); assertEquals(1, pulses.size) }
    }

    @Test fun illustratedThemeCardsSelectOnceOnReleaseAndStackWhenSpaceIsLimited() {
        var compact by mutableStateOf(false)
        var saves = 0
        install {
            Box(Modifier.width(if (compact) 208.dp else 300.dp)) {
                ThemeIllustrationChoices(glass = selected == 0) { glass ->
                    saves++
                    selected = if (glass) 0 else 1
                }
            }
        }
        val glass = compose.onNodeWithTag("theme_liquid_glass")
        val material = compose.onNodeWithTag("theme_material_expressive")
        glass.assertIsSelected().assertHasClickAction()
        material.assertIsNotSelected().assertHasClickAction()
        val group = compose.onNodeWithTag("interface_theme_choices")
        val origin = group.fetchSemanticsNode().boundsInRoot.topLeft
        val a = glass.fetchSemanticsNode().boundsInRoot
        val b = material.fetchSemanticsNode().boundsInRoot
        assertEquals(a.top, b.top, 1f)
        assertEquals(a.bottom, b.bottom, 1f)
        group.performTouchInput { down(a.center - origin); moveTo(b.center - origin) }
        compose.runOnIdle { assertEquals(listOf(HapticFeedbackType.SegmentTick), pulses.map { it.kind }); assertEquals(0, saves) }
        group.performTouchInput { up() }
        compose.mainClock.advanceTimeByFrame()
        material.assertIsSelected()
        compose.runOnIdle { assertEquals(1, saves); assertEquals(1, pulses.size); compact = true }
        compose.mainClock.advanceTimeByFrame()
        assertTrue(material.fetchSemanticsNode().boundsInRoot.top >= glass.fetchSemanticsNode().boundsInRoot.bottom)
        glass.performClick()
        compose.mainClock.advanceTimeByFrame()
        glass.assertIsSelected()
    }

    private val visits = mutableListOf<String>()
    private fun installTabs(rtl: Boolean = false, compact: Boolean = false, expand: () -> Unit = {}) {
        val tabs = listOf("today" to "Today", "week" to "Week", "plans" to "Plans", "settings" to "Settings")
        install {
            CompositionLocalProvider(LocalLayoutDirection provides if (rtl) LayoutDirection.Rtl else LayoutDirection.Ltr) {
                val page = remember { SolidColorBackdrop(Color(0xffeeeeee)) }
                CridBottomNavigation(tabs, tabs[selected].first, { selected.toFloat() },
                    { route -> visits += route; selected = tabs.indexOfFirst { it.first == route } },
                    Modifier.fillMaxWidth(), backdrop = page, minimized = compact, onExpand = expand)
            }
        }
    }

    private fun bar() = compose.onNodeWithTag("bottom_navigation")
    private fun inBar(route: String) = compose.onNodeWithTag("nav_$route").fetchSemanticsNode().boundsInRoot.center -
        bar().fetchSemanticsNode().boundsInRoot.topLeft

    @Test fun fingerDownPicksUpEvenTheSelectedIconAndNeverAddsFeedbackOnReleaseOrLanding() {
        installTabs()
        for (route in listOf("today", "settings")) {
            val before = pulses.size
            val point = inBar(route)
            bar().performTouchInput { down(point) }
            compose.runOnIdle {
                assertEquals(before + 1, pulses.size)
                assertEquals(pickupKind, pulses.last().kind)
                assertEquals(before, visits.size)
            }
            bar().performTouchInput { up() }
            compose.mainClock.advanceTimeBy(850)
            compose.runOnIdle { assertEquals(before + 1, pulses.size); assertEquals(route, visits.last()) }
        }
        assertEquals(listOf("today", "settings"), visits)
    }

    @Test fun fastRtlMoveTicksEveryRealTargetBeforeLiftAndReentryTicksAgain() {
        installTabs(rtl = true)
        val a = inBar("today")
        val b = inBar("week")
        val d = inBar("settings")
        assertTrue(a.x > d.x)
        bar().performTouchInput { down(a); moveTo(d, delayMillis = 12) }
        compose.runOnIdle {
            assertEquals(listOf(pickupKind) + List(3) { HapticFeedbackType.SegmentTick }, pulses.map { it.kind })
            assertEquals(1, pulses.drop(1).map { it.frameTime }.distinct().size)
            assertTrue(visits.isEmpty())
        }
        bar().performTouchInput { moveTo(d + Offset(1f, 0f)); moveTo(b, delayMillis = 12) }
        compose.runOnIdle { assertEquals(6, pulses.size) }
        bar().performTouchInput { moveTo(Offset(b.x, -20f)); moveTo(b) }
        compose.runOnIdle { assertEquals(7, pulses.size); assertTrue(visits.isEmpty()) }
        bar().performTouchInput { up() }
        compose.mainClock.advanceTimeBy(900)
        compose.runOnIdle { assertEquals(listOf("week"), visits); assertEquals(7, pulses.size) }
    }

    @Test fun emptyPaddingCancellationMultitouchAndOptOutDoNotLeakSelectionFeedback() {
        installTabs()
        val a = inBar("today")
        val d = inBar("settings")
        val tabTop = compose.onNodeWithTag("nav_today").fetchSemanticsNode().boundsInRoot.top -
            bar().fetchSemanticsNode().boundsInRoot.top
        assertTrue(tabTop > 1f)
        bar().performTouchInput { click(Offset(a.x, tabTop / 2)) }
        compose.runOnIdle { assertTrue(visits.isEmpty()); assertTrue(pulses.isEmpty()) }
        bar().performTouchInput { down(a); cancel() }
        bar().performTouchInput { down(0, d); down(1, a); up(1); up(0) }
        bar().performTouchInput { down(d); moveTo(Offset(width + 36f, d.y)); up() }
        bar().performTouchInput { down(a); moveTo(Offset(a.x, -30f)); moveTo(d); up() }
        compose.runOnIdle {
            assertEquals(List(4) { pickupKind }, pulses.map { it.kind })
            assertTrue(visits.isEmpty())
            preference = false
        }
        compose.mainClock.advanceTimeByFrame()
        bar().performTouchInput { down(a); moveTo(d, delayMillis = 16); up() }
        compose.mainClock.advanceTimeBy(800)
        compose.runOnIdle { assertEquals(4, pulses.size); assertEquals(listOf("settings"), visits) }
    }

    @Test fun compactIconPicksUpOnDownAndExpandsOnceOnUp() {
        var expansions = 0
        installTabs(compact = true) { expansions++ }
        val button = compose.onNodeWithTag("compact_navigation")
        button.performTouchInput { down(center) }
        compose.runOnIdle { assertEquals(pickupKind, pulses.single().kind); assertEquals(0, expansions) }
        button.performTouchInput { up() }
        compose.mainClock.advanceTimeBy(800)
        compose.runOnIdle { assertEquals(1, expansions); assertEquals(1, pulses.size); assertTrue(visits.isEmpty()) }
    }

    @Test fun accessibilityTabActivationGetsOneTickAndRetargetingCannotPulseForTheOldDestination() {
        installTabs()
        val start = compose.mainClock.currentTime
        activate("nav_settings")
        compose.runOnIdle { assertEquals(3, selected); assertTrue(pulses.isEmpty()) }
        for (frame in 1..60) {
            compose.mainClock.advanceTimeByFrame()
            if (compose.runOnIdle { pulses.isNotEmpty() }) break
        }
        val lens = compose.onNodeWithTag("bottom_navigation_indicator", true).fetchSemanticsNode().boundsInRoot
        val target = compose.onNodeWithTag("nav_settings").fetchSemanticsNode().boundsInRoot
        assertTrue("When the haptic fires, the lens should be entering its destination", abs(target.center.x - lens.center.x) < target.width * .28f)
        compose.runOnIdle {
            assertEquals(3, pulses.single().selected)
            assertTrue(pulses.single().frameTime > start)
            Log.i("GlassHaptics", "Tab 0 to 3: tick after ${pulses.single().frameTime - start} ms, " +
                "lens ${abs(target.center.x - lens.center.x) / target.width} tab widths from destination")
        }
        compose.mainClock.advanceTimeBy(600)
        activate("nav_today")
        compose.mainClock.advanceTimeByFrame()
        activate("nav_plans")
        compose.mainClock.advanceTimeBy(900)
        compose.runOnIdle {
            assertEquals(listOf(3, 2), pulses.map { it.selected })
            assertTrue(pulses.all { it.kind == HapticFeedbackType.SegmentTick })
            animated = false
        }
        compose.mainClock.advanceTimeByFrame()
        val immediateFrame = compose.mainClock.currentTime
        activate("nav_week")
        compose.runOnIdle {
            assertEquals(1, selected)
            assertEquals(3, pulses.size)
            assertEquals(immediateFrame, pulses.last().frameTime)
        }
    }

    @Test fun toolbarPulseBelongsToAnAcceptedReleaseAndOrdinaryButtonsKeepTheirFeedback() {
        var glass by mutableStateOf(true)
        install {
            CompositionLocalProvider(LocalLiquidGlassDark provides if (glass) false else null,
                LocalGlassBackground provides remember { SolidColorBackdrop(Color.White) }) {
                PageToolbarButton({ selected++ }, Modifier.size(48.dp).testTag("action"), enabled) { Box(Modifier.size(12.dp)) }
            }
        }
        val button = compose.onNodeWithTag("action")
        button.performTouchInput { down(center) }
        compose.mainClock.advanceTimeBy(160)
        compose.runOnIdle { assertTrue(pulses.isEmpty()) }
        button.performTouchInput { up() }
        compose.runOnIdle { assertEquals(1, pulses.size); assertEquals(HapticFeedbackType.GestureEnd, pulses.single().kind) }
        button.performTouchInput { down(center); cancel() }
        compose.runOnIdle { enabled = false }
        compose.mainClock.advanceTimeByFrame()
        button.performTouchInput { click(center) }
        compose.runOnIdle { assertEquals(1, pulses.size); glass = false; enabled = true }
        compose.mainClock.advanceTimeByFrame()
        activate("action")
        compose.runOnIdle { assertEquals(HapticFeedbackType.VirtualKey, pulses.last().kind); assertEquals(2, pulses.size) }
    }
}
