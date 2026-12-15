package cn.crid.next.platform

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.drawable.AdaptiveIconDrawable
import android.view.View
import android.widget.FrameLayout
import android.widget.RemoteViews
import androidx.test.platform.app.InstrumentationRegistry
import cn.crid.next.R
import java.io.File
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LauncherArtworkInstrumentedTest {
    private val instrumentation get() = InstrumentationRegistry.getInstrumentation()
    private val context get() = instrumentation.targetContext

    @Test fun nativeMaskAndSingleColorStencilHaveMatchingCalendarSlots() = instrumentation.runOnMainSync {
        val icon = requireNotNull(context.getDrawable(R.mipmap.ic_launcher)) as AdaptiveIconDrawable
        val stencil = requireNotNull(icon.monochrome)
        val side = 540
        val bitmap = Bitmap.createBitmap(side, side, Bitmap.Config.ARGB_8888)
        try {
            icon.setBounds(0, 0, side, side)
            icon.draw(Canvas(bitmap))
            assertEquals(0, Color.alpha(bitmap.getPixel(0, 0)))
            assertEquals(255, Color.alpha(bitmap.getPixel(side / 2, side / 2)))
            capture(bitmap, "adaptive")
            bitmap.eraseColor(Color.TRANSPARENT)
            stencil.setBounds(0, 0, side, side)
            stencil.draw(Canvas(bitmap))
            assertEquals(255, Color.alpha(bitmap.getPixel(54 * 5, 38 * 5)))
            for ((x, y) in listOf(42 to 52, 41 to 65, 54 to 65, 67 to 52)) {
                assertEquals(0, Color.alpha(bitmap.getPixel(x * 5, y * 5)))
            }
            for (y in 0 until side) for (x in 0 until side) {
                if (Color.alpha(bitmap.getPixel(x, y)) == 0) continue
                val dx = x + .5f - side / 2f
                val dy = y + .5f - side / 2f
                assertTrue("Calendar artwork fits the 66 dp circle", dx * dx + dy * dy <= 165f * 165f)
            }
            capture(bitmap, "monochrome")
        } finally { bitmap.recycle() }
    }

    @Test fun galleryPreviewsInflateWithoutAccessToRealTimetables() = instrumentation.runOnMainSync {
        for ((layout, width, height) in listOf(Triple(R.layout.widget_preview_week, 245, 280),
                Triple(R.layout.widget_preview_today, 140, 140))) {
            val view = RemoteViews(context.packageName, layout).apply(context, FrameLayout(context))
            val scale = context.resources.displayMetrics.density
            fun spec(dp: Int) = View.MeasureSpec.makeMeasureSpec((dp * scale).toInt(), View.MeasureSpec.EXACTLY)
            view.measure(spec(width), spec(height))
            view.layout(0, 0, view.measuredWidth, view.measuredHeight)
            assertNotNull(view.findViewById<View>(R.id.preview_date))
            assertTrue(widgetTexts(view).any { it == context.getString(R.string.preview_studio) })
            val bitmap = Bitmap.createBitmap(view.width, view.height, Bitmap.Config.ARGB_8888)
            try {
                view.draw(Canvas(bitmap))
                capture(bitmap, "picker-$width")
            } finally { bitmap.recycle() }
        }
    }

    private fun capture(bitmap: Bitmap, name: String) {
        val directory = File(context.getExternalFilesDir(null), "artwork").apply { mkdirs() }
        File(directory, "$name.png").outputStream().use { assertTrue(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)) }
    }
}
