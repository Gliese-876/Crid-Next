package cn.crid.next.ui

import android.content.res.Configuration
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.displayCutout
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.union
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.Density
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test

class FloatingTabBarLayoutInstrumentedTest {
    @get:Rule val compose = createComposeRule()

    @Test fun compactButtonRetainsExpandedClearanceAboveTheSystemInset() {
        var short by mutableStateOf(false)
        var compact by mutableStateOf(false)
        var bottomInset = 0
        var pixelsPerDp = 1f
        compose.setContent {
            val device = LocalConfiguration.current
            val config = remember(device, short) {
                Configuration(device).apply { screenHeightDp = if (short) 360 else 800 }
            }
            val density = LocalDensity.current
            CompositionLocalProvider(LocalConfiguration provides config,
                LocalDensity provides Density(density.density, fontScale = 1f)) {
                pixelsPerDp = density.density
                bottomInset = WindowInsets.navigationBars.union(WindowInsets.displayCutout).getBottom(density)
                Box(Modifier.fillMaxSize().testTag("window")) {
                    CridBottomNavigation(
                        listOf("today" to "Today", "week" to "Week", "plans" to "Plans", "settings" to "Settings"),
                        "today", { 0f }, {}, Modifier.align(Alignment.BottomCenter),
                        remember { SolidColorBackdrop(Color.White) }, minimized = compact,
                    )
                }
            }
        }
        fun box(tag: String) = compose.onNodeWithTag(tag).fetchSemanticsNode().boundsInRoot
        for (shortWindow in listOf(false, true)) {
            compose.runOnIdle { short = shortWindow; compact = false }
            val expanded = box("bottom_navigation")
            val gap = (box("window").bottom - bottomInset - expanded.bottom) / pixelsPerDp
            assertEquals(if (shortWindow) 10f else 16f, gap, 1f / pixelsPerDp)
            assertEquals(if (shortWindow) 60f else 68f, expanded.height / pixelsPerDp, 1f / pixelsPerDp)
            compose.runOnIdle { compact = true }
            val button = box("compact_navigation")
            assertEquals(if (shortWindow) 52f else 56f, button.height / pixelsPerDp, 1f / pixelsPerDp)
            assertEquals(expanded.bottom, button.bottom, 1f)
            assertEquals(expanded.top, box("bottom_navigation").top, 1f)
        }
    }
}
