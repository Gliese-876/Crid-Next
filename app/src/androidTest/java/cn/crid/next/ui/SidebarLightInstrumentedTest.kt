package cn.crid.next.ui

import android.graphics.Bitmap
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PixelMap
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.zIndex
import androidx.test.platform.app.InstrumentationRegistry
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import kotlin.math.abs
import kotlin.math.roundToInt

class SidebarLightInstrumentedTest {
    @get:Rule val compose = createComposeRule()

    @Test fun onlyTheFacingEdgeAndShadowTakeTheLivePageColorInBothDirections() {
        var reversed by mutableStateOf(false)
        var direction by mutableStateOf(LayoutDirection.Ltr)
        val baseColor = Color(.88f, .88f, .88f)
        compose.setContent {
            CompositionLocalProvider(LocalLayoutDirection provides direction) {
                val page = rememberGlassBackdrop()
                val base = remember { SolidColorBackdrop(baseColor) }
                val light = rememberSidebarLight(page, base)
                Row(Modifier.size(280.dp, 128.dp).background(baseColor).testTag("field")) {
                    Box(light.capture(Modifier.size(140.dp, 128.dp).zIndex(1f))
                        .liquidGlassSurface(light, RoundedCornerShape(16.dp), false, observeTouch = false),
                        contentAlignment = Alignment.Center) { Text("Today", color = Color.Black) }
                    Box(page.capture(Modifier.fillMaxSize()).drawBehind {
                        val margin = 24.dp.toPx()
                        // A stable neutral gutter separates the tile from the glass on both sides.
                        val x = if (direction == LayoutDirection.Ltr) margin else 0f
                        drawRect(baseColor)
                        drawRect(if (reversed) Color.Blue else Color.Red, Offset(x, 0f), Size(size.width - margin, size.height))
                    })
                }
            }
        }
        fun image(label: String): PixelMap {
            val frame = compose.onNodeWithTag("field").captureToImage()
            if (InstrumentationRegistry.getArguments().getString("saveSidebarImages") == "true") {
                val cache = InstrumentationRegistry.getInstrumentation().targetContext.cacheDir
                cache.resolve("sidebar-${direction.name}-$label.png").outputStream().use {
                    frame.asAndroidBitmap().compress(Bitmap.CompressFormat.PNG, 100, it)
                }
            }
            return frame.toPixelMap()
        }
        fun sample(image: PixelMap, inwardDp: Float): Float {
            val along = 140f - inwardDp
            val x = ((if (direction == LayoutDirection.Ltr) along else 280f - along) * image.width / 280f).roundToInt()
            val y = (image.height * .72f).roundToInt()
            return (x - 2..x + 2).map { image[it, y].red - image[it, y].blue }.average().toFloat()
        }
        for (layout in listOf(LayoutDirection.Ltr, LayoutDirection.Rtl)) {
            compose.runOnIdle { direction = layout; reversed = false }
            val red = image("red")
            compose.runOnIdle { reversed = true }
            val blue = image("blue")
            val surface = sample(red, 6f) - sample(blue, 6f)
            val shadow = sample(red, -4f) - sample(blue, -4f)
            val far = abs(sample(red, 112f) - sample(blue, 112f))
            android.util.Log.i("SidebarLightTest", "$layout red-blue channel change at surface/halo/far = $surface / $shadow / $far")
            assertTrue("Neighbouring tile colours should reach the glass face in $layout ($surface)", surface > .10f)
            assertTrue("Colour should extend into the otherwise neutral shadow in $layout ($shadow)", shadow > .07f)
            assertTrue("The far side stays in the host palette in $layout ($far)", far < .02f)
            for (pixels in listOf(red, blue)) {
                val midpoint = if (layout == LayoutDirection.Ltr) pixels.width / 4 else pixels.width * 3 / 4
                val readable = (midpoint - 24..midpoint + 24).any { x ->
                    (pixels.height / 2 - 12..pixels.height / 2 + 12).any { y -> pixels[x, y].green < .15f }
                }
                assertTrue("The sidebar label retains dark ink", readable)
            }
        }
    }
}
