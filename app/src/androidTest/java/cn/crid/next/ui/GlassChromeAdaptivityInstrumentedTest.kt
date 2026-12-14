package cn.crid.next.ui

import android.util.Log
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.unit.dp
import cn.crid.next.MainActivity
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class GlassChromeAdaptivityInstrumentedTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()

    /** Check visible ink and its surrounding material within the very same captured image. */
    private fun inkAndPaper(tag: String, lightPaper: Boolean): Boolean {
        val pixels = compose.onNodeWithTag(tag, useUnmergedTree = true).captureToImage().toPixelMap()
        val values = FloatArray(pixels.width * pixels.height) { i ->
            val p = pixels[i % pixels.width, i / pixels.width]
            .2126f * p.red + .7152f * p.green + .0722f * p.blue
        }.sorted()
        val paper = values[values.size / 2]
        return if (lightPaper) paper > .53f && (paper - values[values.size / 12]) > .35f
        else paper < .36f && (values[values.lastIndex * 95 / 100] - paper) > .42f
    }

    @Test fun scrollingInkAdaptsAsOneToolbarAndTabBarWhileTheOpenedMenuKeepsItsWindowStyle() {
        var paper by mutableStateOf(Color.White)
        var open by mutableStateOf(false)
        compose.runOnUiThread {
            compose.activity.setContent {
                MaterialTheme(colorScheme = cridColorScheme(false).withLiquidGlassColors(false)) {
                    val scene = rememberGlassBackdrop()
                    CompositionLocalProvider(LocalLiquidGlassDark provides false,
                        LocalGlassPage provides scene, LocalGlassBackground provides scene) {
                        Box(Modifier.fillMaxSize()) {
                            Box(scene.capture(Modifier.matchParentSize()).background(paper))
                            Row(Modifier.align(Alignment.Center)) {
                                PageToolbarActions {
                                    Box {
                                        PageToolbarButton(onClick = { open = true }, modifier = Modifier.size(48.dp)
                                            .testTag("open_menu")) {
                                            AppGlyph("add", modifier = Modifier.size(24.dp).testTag("toolbar_add"))
                                        }
                                        AnimatedOverflowMenu(open, { open = false }, {}) {
                                            DropdownMenuItem(text = { Text("Actions", Modifier.testTag("menu_text")) },
                                                onClick = { open = false })
                                        }
                                    }
                                }
                            }
                            CridBottomNavigation(listOf("today" to "Today", "week" to "Week", "plans" to "Plans"),
                                "today", { 0f }, {}, Modifier.align(Alignment.BottomCenter), scene, dark = false)
                        }
                    }
                }
            }
        }
        val tags = listOf("toolbar_add", "nav_icon_week", "nav_icon_plans")
        compose.waitUntil(10_000) { tags.all { inkAndPaper(it, lightPaper = true) } }
        compose.runOnIdle { paper = Color.Black }
        compose.waitUntil(10_000) { tags.all { inkAndPaper(it, lightPaper = false) } }
        compose.onNodeWithTag("open_menu").performClick()
        compose.onNodeWithText("Actions").assertExists()
        compose.waitUntil(10_000) { inkAndPaper("menu_text", lightPaper = true) }
        compose.onNodeWithText("Actions").performClick()
        compose.runOnIdle { paper = Color.White }
        compose.waitUntil(10_000) { tags.all { inkAndPaper(it, lightPaper = true) } }
    }

    @Test fun regularToolbarCastsAStrongerDetachedShadowOverDetailThanBlankPaper() {
        var hasType by mutableStateOf(false)
        lateinit var appearance: GlassAppearance
        var px = 1f
        compose.runOnUiThread {
            compose.activity.setContent {
                val scene = rememberGlassBackdrop()
                appearance = rememberGlassAppearance(scene, false)
                px = LocalDensity.current.density
                Box(Modifier.size(280.dp, 160.dp).testTag("receiver")) {
                    Box(scene.capture(Modifier.matchParentSize()).drawBehind {
                        drawRect(Color(0xFFDCDCDC))
                        if (hasType) repeat(5) { i ->
                            drawRect(Color.Black, Offset((60 + i * 32).dp.toPx(), 32.dp.toPx()),
                                Size(12.dp.toPx(), 48.dp.toPx()))
                        }
                    })
                    Box(Modifier.offset(x = 60.dp, y = 32.dp).size(160.dp, 48.dp)
                        .liquidGlassSurface(scene, CircleShape, false, appearance = appearance))
                }
            }
        }
        fun profile(): List<Float> {
            val frame = compose.onNodeWithTag("receiver").captureToImage().toPixelMap()
            fun luma(yDp: Float) = (100..180).map { x -> frame[(x * px).toInt(), (yDp * px).toInt()].green }.average()
            val plain = luma(153f)
            return listOf(.04f, .22f, .55f).map { (1.0 - luma(80f + it * 48f) / plain).toFloat() }
        }
        val calm = profile()
        compose.runOnIdle { hasType = true }
        compose.waitUntil(8_000) { appearance.detail >= .75f }
        val busy = profile()
        Log.i("GlassAdaptivity", "Shadow attenuation at 4%, 22%, 55% of glass height: blank=$calm detail=$busy")
        assertTrue("On blank paper only a faint shadow remains: $calm", calm[1] in .008f.. .075f)
        assertTrue("The darkest band must sit below the edge: $busy",
            busy[1] > busy[0] + .045f && busy[1] > busy[2] + .045f)
        assertTrue("Content entering beneath the glass must increase its cast shadow: $calm to $busy",
            busy[1] > calm[1] + .09f)
    }
}
