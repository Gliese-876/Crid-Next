package cn.crid.next.ui

import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import cn.crid.next.MainActivity
import kotlin.math.roundToInt
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class TabTrayShadowInstrumentedTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()

    @Test fun flatPaperHasOnlyAShortContactShadowUnderTheOuterTray() {
        val paper = Color(0xFFF6F6F8)
        compose.runOnUiThread {
            compose.activity.setContent {
                MaterialTheme(colorScheme = cridColorScheme(false).withLiquidGlassColors(false)) {
                    Box(Modifier.fillMaxSize().background(paper).testTag("paper"), contentAlignment = Alignment.Center) {
                        CridBottomNavigation(listOf("today" to "Today", "week" to "Week", "plans" to "Plans", "settings" to "Settings"),
                            "settings", { 3f }, {}, backdrop = remember { SolidColorBackdrop(paper) })
                    }
                }
            }
        }
        val stage = compose.onNodeWithTag("paper")
        val bar = compose.onNodeWithTag("bottom_navigation").fetchSemanticsNode().boundsInRoot
        val stageOrigin = stage.fetchSemanticsNode().boundsInRoot.topLeft
        val pixels = stage.captureToImage().toPixelMap()
        fun green(offsetInBarHeights: Float): Double {
            val x = (bar.center.x - stageOrigin.x).roundToInt()
            val y = (bar.bottom - stageOrigin.y + bar.height * offsetInBarHeights).roundToInt()
            return (x-8..x+8).map { pixels[it, y].green.toDouble() }.average()
        }
        val uncovered = green(.60f)
        val differences = listOf(.01f, .04f, .12f, .22f).map { (uncovered-green(it))*255 }
        android.util.Log.i("GlassTabShadow", "Outer tray darkening at .01/.04/.12/.22 H (0–255) = $differences")
        assertTrue("A tab bar must not cast the detached toolbar shadow: $differences",
            differences[0] in -.5..15.0 && differences[1] in -.5..7.0 &&
                kotlin.math.abs(differences[2]) <= 1.1 && kotlin.math.abs(differences[3]) <= 1.1)
    }
}
