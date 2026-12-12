package cn.crid.next.ui

import android.graphics.PixelFormat
import android.graphics.PorterDuff
import android.hardware.HardwareBuffer
import android.media.ImageReader
import android.os.Handler
import android.os.Looper
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.drawscope.CanvasDrawScope
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import kotlinx.coroutines.channels.Channel

/** Reuse one small hardware target for this observer's lifetime. The display list is
 * recorded on the UI thread. Only this target is submitted and read on the worker. */
internal class GlassSampleBuffer(private val size: IntSize) : AutoCloseable {
    private val reader = ImageReader.newInstance(size.width, size.height, PixelFormat.RGBA_8888, 2,
        HardwareBuffer.USAGE_GPU_COLOR_OUTPUT or HardwareBuffer.USAGE_CPU_READ_OFTEN)
    private val ready = Channel<Unit>(Channel.CONFLATED)
    private val drawScope = CanvasDrawScope()
    private val density = Density(1f)
    private val extent = Size(size.width.toFloat(), size.height.toFloat())
    private val pixels = IntArray(size.width * size.height)

    init {
        reader.setOnImageAvailableListener({ ready.trySend(Unit) }, Handler(Looper.getMainLooper()))
    }

    suspend fun read(layer: GraphicsLayer): IntArray? {
        val surface = reader.surface
        val canvas = surface.lockHardwareCanvas()
        try {
            canvas.drawColor(android.graphics.Color.TRANSPARENT, PorterDuff.Mode.CLEAR)
            drawScope.draw(density, LayoutDirection.Ltr, Canvas(canvas), extent) { drawLayer(layer) }
        } finally {
            surface.unlockCanvasAndPost(canvas)
        }
        ready.receive()
        return reader.acquireLatestImage()?.use { image ->
            val plane = image.planes.single()
            val bytes = plane.buffer
            val first = bytes.position()
            for (y in 0 until size.height) {
                val row = first + y * plane.rowStride
                for (x in 0 until size.width) {
                    val pos = row + x * plane.pixelStride
                    val a = bytes.get(pos + 3).toInt() and 255
                    val r = bytes.get(pos).toInt() and 255
                    val g = bytes.get(pos + 1).toInt() and 255
                    val b = bytes.get(pos + 2).toInt() and 255
                    // GPU colour buffers are premultiplied. Match Bitmap.getPixels for any
                    // translucent source that wasn't already composited onto the page.
                    pixels[y * size.width + x] = if (a == 0 || a == 255) android.graphics.Color.argb(a, r, g, b)
                        else android.graphics.Color.argb(a, straight(r, a), straight(g, a), straight(b, a))
                }
            }
            pixels
        }
    }

    override fun close() {
        reader.setOnImageAvailableListener(null, null)
        reader.close()
        ready.close()
    }

    private fun straight(channel: Int, alpha: Int) = ((channel * 255 + alpha / 2) / alpha).coerceAtMost(255)
}
