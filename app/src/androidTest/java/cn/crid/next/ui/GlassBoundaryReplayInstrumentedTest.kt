package cn.crid.next.ui

import android.graphics.Bitmap
import android.graphics.BitmapShader
import android.graphics.Canvas
import android.graphics.Color as PixelColor
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.Shader
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.PixelCopy
import android.view.Window
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import cn.crid.next.MainActivity
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlin.math.abs
import kotlin.math.roundToInt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Replay the boundary visible outside the capsule in WWDC25/219, starting at 915 s.
 * The position is in capsule heights, sampled every eight frames of the 29.97 fps video. */
class GlassBoundaryReplayInstrumentedTest {
    private data class Sample(val seconds: Float, val blackFraction: Float, val ink: Int)
    /** Optional calibration input: two background colours per row, sampled outside the lens. */
    private class ReplayPlate(bytes: ByteArray) {
        private val paint = Paint(Paint.FILTER_BITMAP_FLAG)
        private val matrix = Matrix()
        private val shaders: Array<BitmapShader>

        init {
            val frameBytes = 2 * 202 * 3
            require(bytes.size == 216 * frameBytes) { "Expected 216 frames of 2×202 RGB samples" }
            shaders = Array(216) { frame ->
                val colors = IntArray(2 * 202) { i ->
                    val p = frame * frameBytes + 3 * i
                    PixelColor.rgb(bytes[p].toInt() and 255, bytes[p+1].toInt() and 255, bytes[p+2].toInt() and 255)
                }
                val bitmap = Bitmap.createBitmap(colors, 2, 202, Bitmap.Config.ARGB_8888)
                BitmapShader(bitmap, Shader.TileMode.CLAMP, Shader.TileMode.CLAMP).apply {
                    setFilterMode(BitmapShader.FILTER_MODE_LINEAR)
                }
            }
        }

        fun draw(canvas: Canvas, size: Size, center: Offset, capsuleWidth: Float, capsuleHeight: Float, frame: Int) {
            val sx = capsuleWidth / 246f
            val sy = capsuleHeight / 108f
            // Map the two texel centres to SD source x=256.5 and 704.5, relative to
            // capsule centre (480,270). Rows start at source y=169.
            matrix.setScale(448f * sx, sy)
            matrix.postTranslate(center.x - (223.5f + 224f) * sx, center.y - 101f * sy)
            val shader = shaders[frame.coerceIn(shaders.indices)]
            shader.setLocalMatrix(matrix)
            paint.shader = shader
            canvas.drawRect(0f, 0f, size.width, size.height, paint)
        }
    }
    private val edge = floatArrayOf(1.333f, 1.333f, 1.333f, 1.194f, .963f, .713f, .472f,
        .259f, .083f, -.056f, -.167f, -.241f, -.296f, -.296f, -.296f, -.296f,
        -.296f, -.296f, -.296f, -.296f, -.296f, -.278f, -.028f, .296f, .657f, 1.028f, 1.333f)

    private fun boundary(seconds: Float): Float {
        val position = (seconds * (30_000f / 1001f / 8f)).coerceIn(0f, edge.lastIndex.toFloat())
        val i = position.toInt()
        return edge[i] + (edge[(i + 1).coerceAtMost(edge.lastIndex)] - edge[i]) * (position - i)
    }

    @Test fun movingBoundaryChangesTheMaterialAtTheSamePositionInDifferentDirections() {
        val args = InstrumentationRegistry.getArguments()
        val plate = if (args.getString("replayPlate") == "true") {
            val name = requireNotNull(args.getString("plateFile"))
            require(name.matches(Regex("glass-plate-[0-9a-f]{32}\\.rgb")))
            val cache = InstrumentationRegistry.getInstrumentation().targetContext.cacheDir
            ReplayPlate(File(cache, name).readBytes())
        } else null
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            var start by mutableLongStateOf(0L)
            lateinit var window: Window
            lateinit var probe: Rect
            val placed = CountDownLatch(1)
            scenario.onActivity { activity ->
                window = activity.window
                activity.setContent {
                    val scene = rememberGlassBackdrop()
                    val appearance = rememberGlassAppearance(scene, false)
                    var edgeY by remember { mutableFloatStateOf(edge.first()) }
                    var plateFrame by remember { mutableIntStateOf(0) }
                    LaunchedEffect(start) {
                        if (start != 0L) do {
                            val seconds = withFrameNanos { (it - start) / 1_000_000_000f }
                            edgeY = boundary(seconds)
                            if (plate != null) plateFrame = (seconds * (30_000f / 1001f)).toInt()
                        } while (seconds < 7.2f)
                    }
                    Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                        Box(scene.capture(Modifier.fillMaxSize()).drawBehind {
                            val height = 52.dp.toPx()
                            if (plate != null) {
                                plate.draw(drawContext.canvas.nativeCanvas, size, center, 118.dp.toPx(), height, plateFrame)
                            } else {
                                drawRect(Color(0xFFD9D9D9))
                                val y = center.y - height * .5f + height * edgeY
                                drawRect(Color.Black, Offset(0f, y), Size(size.width, size.height-y))
                            }
                        })
                        Box(Modifier.size(118.dp, 52.dp).onGloballyPositioned {
                            val origin = it.localToWindow(Offset.Zero)
                            if (placed.count > 0) Log.i("GlassAdaptivity", "Replay capsule in window: " +
                                "${origin.x.roundToInt()},${origin.y.roundToInt()},${it.size.width},${it.size.height}")
                            // Capture the moving field beside the capsule and its lower probe
                            // in one frame. PixelCopy completion can lag behind display vsync.
                            probe = Rect((origin.x - it.size.height * .3f).roundToInt(), origin.y.roundToInt(),
                                (origin.x + it.size.width * .5f + 4f).roundToInt(),
                                (origin.y + it.size.height).roundToInt())
                            placed.countDown()
                        }.liquidGlassSurface(scene, CircleShape, false, appearance = appearance))
                    }
                }
            }
            assertTrue(placed.await(5, TimeUnit.SECONDS))
            val bitmap = Bitmap.createBitmap(80, 60, Bitmap.Config.ARGB_8888)
            val main = Handler(Looper.getMainLooper())
            val samples = mutableListOf<Sample>()
            fun copyFrame() {
                val returned = CountDownLatch(1)
                var result = PixelCopy.ERROR_UNKNOWN
                PixelCopy.request(window, probe, bitmap, { result = it; returned.countDown() }, main)
                assertTrue(returned.await(3, TimeUnit.SECONDS))
                assertEquals(PixelCopy.SUCCESS, result)
            }
            try {
                copyFrame()
                scenario.onActivity { start = System.nanoTime() }
                while ((System.nanoTime() - start) < 7_300_000_000L) {
                    copyFrame()
                    val darkRows = (0 until bitmap.height).count { PixelColor.green(bitmap.getPixel(1, it)) < 52 }
                    samples += Sample((System.nanoTime() - start) / 1_000_000_000f,
                        darkRows.toFloat() / bitmap.height, PixelColor.green(bitmap.getPixel(76, 48)))
                    Thread.sleep(22)
                }
            } finally { bitmap.recycle() }
            fun halfCovered(interval: ClosedFloatingPointRange<Float>): Sample {
                val sample = samples.filter { it.seconds in interval }.minByOrNull { abs(it.blackFraction - .5f) }
                return requireNotNull(sample).also {
                    assertTrue("No frame near the middle of the sweep: $it", abs(it.blackFraction - .5f) < .18f)
                }
            }
            val outward = halfCovered(.6f..3.2f)
            val entering = outward.ink
            val hold = samples.filter { it.seconds in 3.3f..5.3f }.map { it.ink }.sorted()
            val settled = hold[hold.size / 2]
            val leaving = halfCovered(5.4f..7.2f).ink
            fun crossing(f: Float) = samples.first { it.seconds >= outward.seconds &&
                it.ink <= entering + (settled - entering) * f }.seconds
            val t10 = crossing(.10f)
            val t90 = crossing(.90f)
            Log.i("GlassAdaptivity", "WWDC boundary replay lower probe (enter, settled, leave) = " +
                "$entering, $settled, $leaving; 10/90% at $t10 / $t90 s")
            assertTrue("The same black background must show the inherited light appearance on entry and dark on exit",
                entering in 118..169 && settled in 13..36 && leaving < entering - 60)
        }
    }
}
