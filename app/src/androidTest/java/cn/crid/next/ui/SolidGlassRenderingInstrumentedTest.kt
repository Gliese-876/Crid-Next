package cn.crid.next.ui

import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.dp
import cn.crid.next.MainActivity
import com.kyant.backdrop.backdrops.rememberCanvasBackdrop
import kotlin.math.abs
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class SolidGlassRenderingInstrumentedTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()

    @Test fun uniformAndCapturedPaperGiveTheSameOpticalImage() {
        val motion = GlassMotion(true)
        var direct by mutableStateOf(false)
        var paper by mutableStateOf(Color.White)
        var useAperture by mutableStateOf(false)
        var material by mutableStateOf(GlassMaterial.Regular)
        var dark by mutableStateOf(false)
        compose.runOnUiThread {
            compose.activity.setContent {
                CompositionLocalProvider(LocalGlassMotion provides motion) {
                    val argb = paper.toArgb()
                    val source = if (direct) remember(paper) { SolidColorBackdrop(paper) }
                        else rememberCanvasBackdrop { drawContext.canvas.nativeCanvas.drawColor(argb) }
                    Box(Modifier.size(200.dp, 132.dp).background(Color(0xff585767)).testTag("frame"),
                        contentAlignment = Alignment.Center) {
                        Box(Modifier.size(156.dp, 84.dp).liquidGlassSurface(source, RoundedCornerShape(23.dp),
                            dark, material, aperture = if (!useAperture) null else { size, _ ->
                                Rect(3.2.dp.toPx(), 4.6.dp.toPx(), size.width - 8.7.dp.toPx(), size.height)
                            }))
                    }
                }
            }
        }
        fun image() = compose.onNodeWithTag("frame").captureToImage().toPixelMap()
        val papers = listOf(Color.White, Color(0xff101012), Color(0xff58a0db), Color(0x99db7744))
        papers.forEachIndexed { index, color ->
            compose.runOnIdle {
                direct = false
                dark = index == 1
                material = if (index == 2) GlassMaterial.Clear else GlassMaterial.Regular
                useAperture = index > 1
                motion.tilt = if (index > 0) Offset(-.38f, .75f) else Offset.Zero
                paper = color
            }
            val expected = image()
            compose.runOnIdle { direct = true }
            val actual = image()
            var sum = 0L
            var worst = 0
            var peak = ""
            var outliers = 0
            for (y in 0 until expected.height) for (x in 0 until expected.width) {
                val a = actual[x, y].toArgb()
                val b = expected[x, y].toArgb()
                for (shift in 0..16 step 8) {
                    val difference = abs(((a ushr shift) and 255) - ((b ushr shift) and 255))
                    sum += difference
                    if (difference > 5) outliers++
                    if (difference > worst) {
                        worst = difference
                        peak = "($x, $y), direct=${a.toUInt().toString(16)}, captured=${b.toUInt().toString(16)}"
                    }
                }
            }
            val mean = sum.toDouble() / (3 * expected.width * expected.height)
            android.util.Log.i("SolidGlassTest", "Paper $index: mean=$mean, maximum=$worst/255 at $peak, outliers=$outliers")
            assertTrue("Direct versus captured paper $index: mean=$mean, maximum=$worst", mean < .3 && worst <= 5)
        }
    }
}
