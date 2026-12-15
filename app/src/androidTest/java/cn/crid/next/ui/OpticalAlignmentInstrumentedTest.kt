package cn.crid.next.ui

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import kotlin.math.abs

/** Compare the vector estimates with Android's independent text rasterizer. */
class OpticalAlignmentInstrumentedTest {
    @Test fun centerSingleAndDoubleDigitDatesWithoutMovingClocks() {
        val bitmap = Bitmap.createBitmap(256, 148, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        val pixels = IntArray(bitmap.width * bitmap.height)
        val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
            color = Color.WHITE
            textSize = 112f
            textAlign = Paint.Align.CENTER
        }
        try {
            for (face in listOf(Typeface.DEFAULT_BOLD, Typeface.DEFAULT)) {
                paint.typeface = face
                var before = 0f
                var after = 0f
                for (date in 1..31) {
                    val text = date.toString()
                    bitmap.eraseColor(Color.TRANSPARENT)
                    canvas.drawText(text, bitmap.width / 2f, 113f, paint)
                    bitmap.getPixels(pixels, 0, bitmap.width, 0, 0, bitmap.width, bitmap.height)
                    var mass = 0L
                    var moment = 0L
                    var left = bitmap.width
                    var right = 0
                    pixels.forEachIndexed { i, pixel ->
                        val ink = Color.alpha(pixel)
                        if (ink > 0) {
                            val x = i % bitmap.width
                            left = minOf(left, x)
                            right = maxOf(right, x)
                            mass += ink
                            moment += ink * x
                        }
                    }
                    val visual = .4f * (left + right + 1) / 2 + .6f * (moment.toFloat() / mass + .5f)
                    val shift = OpticalAlignment.shift(text, face, paint.textSize)
                    val error = visual - bitmap.width / 2f
                    before += abs(error)
                    after += abs(error + shift)
                    assertTrue("Day $date must stay inside the date slot", abs(shift) <= .086f * paint.textSize)
                    if (date == 15) assertTrue("The 5 carries more ink than the 1", shift < 0f)
                }
                assertTrue("The date strip must be more balanced (before $before, after $after)", after < before * .6f)
                assertEquals(0f, OpticalAlignment.shift("12:11", face, 14f), 0f)
                assertEquals(OpticalAlignment.shift("15", face, 14f) * 2f, OpticalAlignment.shift("15", face, 28f), .001f)
            }
        } finally {
            bitmap.recycle()
        }
    }
}
