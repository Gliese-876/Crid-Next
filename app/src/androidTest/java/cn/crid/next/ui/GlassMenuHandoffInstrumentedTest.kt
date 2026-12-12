package cn.crid.next.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.test.espresso.Espresso
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test

class GlassMenuHandoffInstrumentedTest {
    @get:Rule val compose = createComposeRule()

    private class Fixture {
        var expanded by mutableStateOf(false)
        var closed = 0
        var choices = 0
        val focus = FocusRequester()
    }

    private fun install(direction: LayoutDirection): Fixture {
        val fixture = Fixture()
        compose.setContent {
            val background = remember { SolidColorBackdrop(Color(0xffe6e6e6)) }
            val source = remember { GlassMenuSource() }
            MaterialTheme {
                CompositionLocalProvider(LocalGlassBackground provides background, LocalGlassPage provides background,
                    LocalLiquidGlassDark provides false, LocalLayoutDirection provides direction) {
                    Box(Modifier.fillMaxSize().background(Color(0xffe6e6e6))) {
                        Box(Modifier.align(Alignment.TopEnd).padding(24.dp)) {
                            Row(Modifier.testTag("group")) {
                                PageToolbarActions(source) {
                                    PageToolbarButton({}, Modifier.size(48.dp)) {
                                        Box(Modifier.size(14.dp).testTag("source_signal").background(Color.Magenta))
                                    }
                                    repeat(2) { PageToolbarButton({}, Modifier.size(48.dp)) { Text("+") } }
                                    Box(source.trackTrigger(Modifier)) {
                                        PageToolbarButton({ fixture.expanded = true },
                                            Modifier.size(48.dp).focusRequester(fixture.focus).testTag("trigger")) { Text("⋮") }
                                        AnimatedOverflowMenu(fixture.expanded, { fixture.expanded = false },
                                            { fixture.closed++ }, Modifier.testTag("popup"), source) {
                                            listOf("One", "Two", "Three").forEach { name ->
                                                DropdownMenuItem(text = { Text(name) },
                                                    onClick = { fixture.choices++; fixture.expanded = false })
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        compose.waitForIdle()
        return fixture
    }

    private fun screenBounds(tag: String): Rect {
        val coordinates = compose.onNodeWithTag(tag, useUnmergedTree = true).fetchSemanticsNode().layoutInfo.coordinates
        return Rect(coordinates.localToScreen(Offset.Zero),
            coordinates.localToScreen(Offset(coordinates.size.width.toFloat(), coordinates.size.height.toFloat())))
    }

    private fun markerFraction(): Float {
        val pixels = compose.onNodeWithTag("source_signal", useUnmergedTree = true).captureToImage().toPixelMap()
        var ink = 0
        for (y in 0 until pixels.height) for (x in 0 until pixels.width) {
            val color = pixels[x, y]
            if (color.red > .8f && color.blue > .8f && color.green < .22f) ink++
        }
        return ink.toFloat() / (pixels.width * pixels.height)
    }

    @Test fun theMenuReplacesItsSourceAndNativeBackReturnsTheKeyboardFocus() {
        val fixture = install(LayoutDirection.Ltr)
        val group = screenBounds("group")
        val trigger = screenBounds("trigger")
        // Android's touch mode excludes icon buttons from the keyboard focus chain.
        InstrumentationRegistry.getInstrumentation().sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_TAB)
        compose.runOnIdle { fixture.focus.requestFocus() }
        compose.onNodeWithTag("trigger").assertIsFocused()
        assertTrue(markerFraction() > .8f)
        compose.onNodeWithTag("trigger").performKeyInput { pressKey(Key.Enter) }
        compose.waitForIdle()
        val popup = screenBounds("popup")
        assertEquals(group.top, popup.top, 2f)
        assertEquals(group.right, popup.right, 2f)
        // The marker is outside the popup window, so the popup cannot simply be covering it.
        assertTrue(screenBounds("source_signal").right < popup.left)
        assertTrue("The source must yield the entire grouped surface", markerFraction() < .02f)
        Espresso.pressBack()
        // The source window confirms its return on an Android frame after the Compose animation.
        compose.waitUntil(5_000) { fixture.closed == 1 }
        compose.onNodeWithTag("popup").assertDoesNotExist()
        compose.onNodeWithTag("trigger").assertIsFocused()
        assertEquals(trigger, screenBounds("trigger"))
        assertTrue(markerFraction() > .8f)
        compose.runOnIdle { assertEquals(1, fixture.closed); assertEquals(0, fixture.choices) }
    }

    @Test fun mirroredMenuAnchorsAtTheGroupAndCanReverseBeforeItsSourceReappears() {
        val fixture = install(LayoutDirection.Rtl)
        val group = screenBounds("group")
        compose.onNodeWithTag("trigger").performClick()
        compose.waitForIdle()
        assertEquals(group.left, screenBounds("popup").left, 2f)
        compose.mainClock.autoAdvance = false
        try {
            compose.runOnIdle { fixture.expanded = false }
            compose.mainClock.advanceTimeBy(64)
            compose.runOnIdle { fixture.expanded = true }
            compose.mainClock.advanceTimeBy(1_000)
            assertTrue(markerFraction() < .02f)
            // Renderer commits run on Android's frame clock, independently of the
            // test animation clock that deliberately interrupted this return.
            compose.mainClock.autoAdvance = true
            compose.onNodeWithText("Two").performClick()
            compose.waitUntil(4_000) { fixture.closed == 1 }
            assertTrue(markerFraction() > .8f)
            compose.runOnIdle { assertEquals(1, fixture.closed); assertEquals(1, fixture.choices) }
        } finally {
            compose.mainClock.autoAdvance = true
        }
    }

    @Test fun tappingOutsideTheGrowingLensDismissesWithoutInvokingAnInvisibleItem() {
        val fixture = install(LayoutDirection.Ltr)
        compose.mainClock.autoAdvance = false
        try {
            compose.runOnIdle { fixture.expanded = true }
            compose.mainClock.advanceTimeByFrame()
            val window = compose.onNodeWithTag("popup")
            window.assertExists().performTouchInput { click(Offset(width * .12f, height * .85f)) }
            compose.mainClock.advanceTimeBy(1_000)
            window.assertDoesNotExist()
            assertTrue(markerFraction() > .8f)
            compose.runOnIdle { assertEquals(1, fixture.closed); assertEquals(0, fixture.choices) }
        } finally {
            compose.mainClock.autoAdvance = true
        }
    }
}
