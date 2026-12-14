package cn.crid.next.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import kotlin.math.abs

class GlassScrollEdgeInstrumentedTest {
    @get:Rule val compose = createComposeRule()

    @Test fun fineStrokesDissolveWithoutRepeatingAndReturnContinuouslyAtTheEdge() {
        var density = 1f
        compose.setContent {
            val scene = rememberGlassBackdrop()
            Box(Modifier.size(200.dp, 130.dp).testTag("fine_strokes")) {
                Box(scene.capture(Modifier.matchParentSize()).drawBehind {
                    density = this.density
                    drawRect(Color.Black)
                    val period = 4.dp.toPx()
                    var x = 0f
                    while (x < size.width) {
                        drawRect(Color.White, Offset(x, 0f), Size(period / 2, size.height))
                        x += period
                    }
                })
                Box(Modifier.fillMaxWidth().height(100.dp)
                    .softScrollEdge(scene, remember { GlassAppearance(true) }, true, Color.Black))
            }
        }
        val pixels = compose.onNodeWithTag("fine_strokes").captureToImage().toPixelMap()
        val interior = (40 * density).toInt() until (160 * density).toInt()
        fun contrast(y: Int): Float = interior.maxOf { pixels[it, y].green } - interior.minOf { pixels[it, y].green }
        val top = (18 * density).toInt()
        val outside = (104 * density).toInt()
        val profile = (top..outside).map(::contrast)
        assertTrue("Fine stripes must lose their contrast behind the title: ${profile.first()}", profile.first() < .045f)
        assertTrue("The same stripes remain sharp outside the scroll edge", profile.last() > .92f)
        val step = profile.zipWithNext { a, b -> abs(a - b) }.max()
        assertTrue("The strongest single-pixel transition must be gradual: $step", step < .10f)
    }

    @Test fun listUnderHeaderSoftensProgressivelyAndUniformAreasKeepTheirOwnColor() {
        lateinit var list: LazyListState
        lateinit var scope: CoroutineScope
        var density = 1f
        compose.setContent {
            scope = rememberCoroutineScope()
            val background = remember { SolidColorBackdrop(Color(0xFFCCCCCC)) }
            CompositionLocalProvider(LocalGlassBackground provides background, LocalLiquidGlassDark provides false) {
                PageChrome(Modifier.size(220.dp, 170.dp).background(background.color).testTag("edge"),
                    underlap = true, header = { Spacer(Modifier.fillMaxWidth().height(88.dp)) }) {
                    list = pageListState()
                    LazyColumn(state = list, contentPadding = PaddingValues(top = LocalFloatingToolbarPadding.current)) {
                        items(9) {
                            Box(Modifier.fillMaxWidth().height(80.dp).drawBehind {
                                density = this.density
                                drawRect(Color(0xFF303030))
                                drawRect(Color(0xFFCCCCCC), Offset(size.width / 2, 0f), Size(size.width / 2, size.height))
                            })
                        }
                    }
                }
            }
        }
        val page = compose.onNodeWithTag("edge")
        fun pixels() = page.captureToImage().toPixelMap()
        assertEquals("At rest the header sees the uniform page", 204f / 255, pixels()[30, 30].green, .02f)
        compose.runOnIdle { scope.launch { list.scrollToItem(3) } }
        compose.waitForIdle()
        val image = pixels()
        fun transitionWidth(yDp: Int): Int {
            val row = (yDp * density).toInt()
            val left = image[image.width / 8, row].green
            val right = image[image.width * 7 / 8, row].green
            val lower = left + .20f * (right - left)
            val upper = left + .80f * (right - left)
            return (image.width / 3 until image.width * 2 / 3).count { image[it, row].green in lower..upper }
        }
        val upper = transitionWidth(20)
        val nearEnd = transitionWidth(106)
        val outside = transitionWidth(126)
        assertTrue("The same sharp edge must spread only beneath the header ($upper, $nearEnd, $outside)",
            upper > 3f * density && nearEnd < upper / 2 && outside <= 1)
        val top = image[image.width / 8, (20 * density).toInt()].green
        assertTrue("Upper content should dissolve into the light page behind the title: $top", top > .63f)
        assertEquals("List content keeps its exact gray beyond the toolbar", 48f / 255, image[image.width / 8, (126 * density).toInt()].green, .015f)
        assertEquals("A uniform bright region should retain its gray", 204f / 255, image[image.width * 7 / 8, (20 * density).toInt()].green, .015f)
    }
}
