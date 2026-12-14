package cn.crid.next.ui

import androidx.activity.compose.setContent
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import cn.crid.next.MainActivity
import org.junit.After
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import java.time.LocalDate
import kotlin.math.abs

class WeekPagesInstrumentedTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()
    private val monday = LocalDate.of(2026, 9, 7)
    private var date by mutableStateOf(monday)
    private var motionEnabled by mutableStateOf(true)
    private var selected: LocalDate? = null
    private val live = mutableSetOf<LocalDate>()

    private fun install() {
        compose.activity.setContent {
            Box(Modifier.size(240.dp).testTag("viewport")) {
                CompositionLocalProvider(LocalMotionEnabled provides motionEnabled) {
                    WeekPages(date) { week ->
                        DisposableEffect(week) {
                            live += week
                            onDispose { live -= week }
                        }
                        Box(Modifier.fillMaxSize().testTag(week.toString()).clickable { selected = week })
                    }
                }
            }
        }
        compose.waitForIdle()
        compose.mainClock.autoAdvance = false
    }

    @After fun resume() { compose.mainClock.autoAdvance = true }

    private fun turn(weeks: Long, ms: Long) {
        compose.runOnUiThread { date = monday.plusWeeks(weeks) }
        compose.mainClock.advanceTimeBy(ms)
    }

    private fun checkSettled() {
        compose.onAllNodes(hasClickAction() and hasAnyAncestor(hasTestTag("viewport")), useUnmergedTree = true)
            .assertCountEquals(1)
        compose.onNodeWithTag(date.toString()).assertIsDisplayed().performTouchInput { click() }
        compose.runOnIdle {
            assertEquals(date, selected)
            assertEquals(setOf(date), live)
        }
    }

    @Test fun reusingAndReleasingTheAdjacentWeekLeavesOnlyVisibleDatesInteractive() {
        install()
        turn(1, 1_200)
        checkSettled()
        compose.onNodeWithTag(monday.toString(), useUnmergedTree = true).assertDoesNotExist()
        turn(2, 1_200)
        checkSettled()
        turn(0, 1_200)
        checkSettled()
        compose.mainClock.advanceTimeBy(4_000)
        turn(-1, 1_200)
        checkSettled()
    }

    @Test fun reversingAnUnfinishedTurnKeepsBothPagesAtTheirCurrentPositions() {
        install()
        turn(1, 80)
        fun x(week: LocalDate) = compose.onNodeWithTag(week.toString()).fetchSemanticsNode().positionInRoot.x
        val width = compose.onNodeWithTag("viewport").fetchSemanticsNode().size.width.toFloat()
        val old = x(monday)
        val incoming = x(date)
        assertTrue(incoming > 0f && old < 0f)
        assertEquals(width, incoming - old, 1f)
        turn(0, 32)
        assertTrue(abs(x(monday) - old) < width * .3f)
        assertEquals(width, x(monday.plusWeeks(1)) - x(monday), 1f)
        compose.mainClock.advanceTimeBy(1_200)
        checkSettled()
    }

    @Test fun repeatedArrowsAndReturnToCurrentWeekSettleOnTheLastRequestedDate() {
        install()
        for (offset in listOf(1L, 2L, 3L, -2L, 4L, 0L)) turn(offset, 48)
        compose.mainClock.advanceTimeBy(1_200)
        checkSettled()
        compose.onNodeWithTag(monday.plusWeeks(4).toString()).assertDoesNotExist()
        turn(2, 64)
        compose.runOnUiThread { motionEnabled = false }
        compose.mainClock.advanceTimeBy(48)
        checkSettled()
        turn(0, 48)
        checkSettled()
    }

    @Test fun modalOriginUsesTheLatestLayoutAndForgetsItsSourceWhenRemoved() {
        val origin = ModalOrigin()
        var shifted by mutableStateOf(false)
        var shown by mutableStateOf(true)
        compose.activity.setContent {
            Box(Modifier.fillMaxSize()) {
                if (shown) Box(Modifier.offset { IntOffset(0, (if (shifted) 180.dp else 40.dp).roundToPx()) }
                    .size(48.dp).modalOrigin(origin).testTag("source").clickable { origin.capture() })
            }
        }
        compose.onNodeWithTag("source").performClick()
        val first = compose.runOnIdle {
            val view = compose.activity.window.decorView
            val config = view.resources.configuration
            assertTrue(origin.isValid(view, config.screenWidthDp, config.screenHeightDp))
            requireNotNull(origin.snapshot()).center.y
        }
        compose.runOnIdle { shifted = true }
        compose.runOnIdle {
            val view = compose.activity.window.decorView
            val config = view.resources.configuration
            assertFalse(origin.isValid(view, config.screenWidthDp, config.screenHeightDp))
        }
        compose.onNodeWithTag("source").performClick()
        compose.runOnIdle {
            assertTrue(requireNotNull(origin.snapshot()).center.y > first)
            shown = false
        }
        compose.runOnIdle { assertNull(origin.snapshot()) }
    }
}
