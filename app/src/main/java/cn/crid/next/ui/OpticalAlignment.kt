package cn.crid.next.ui

import android.graphics.Paint
import android.graphics.Path
import android.graphics.Typeface
import android.util.LruCache
import kotlin.math.abs

/** Moves the ink inside a short centered label. Hit regions and grid coordinates stay fixed. */
internal object OpticalAlignment {
    private const val EM = 64f
    private data class Key(val text: String, val face: Typeface)

    // Store em fractions so a font-scale or density change needs no new outlines.
    private val positions = object : LruCache<Key, Float>(384) {
        override fun create(key: Key): Float {
            val paint = Paint(Paint.ANTI_ALIAS_FLAG or Paint.SUBPIXEL_TEXT_FLAG).apply {
                typeface = key.face
                textSize = EM
            }
            val text = key.text
            val path = Path()
            paint.getTextPath(text, 0, text.length, 0f, 0f, path)
            if (path.isEmpty) return 0f
            val points = path.approximate(EM / 256f)
            var twiceArea = 0.0
            var moment = 0.0
            var left = Float.POSITIVE_INFINITY
            var right = Float.NEGATIVE_INFINITY
            for (i in points.indices step 3) {
                val x = points[i + 1]
                left = minOf(left, x)
                right = maxOf(right, x)
                // A move to the next contour has no length. Signed areas preserve
                // the counters in 0, 6, 8 and 9, including the two counters of 8.
                if (i == 0 || points[i] == points[i - 3]) continue
                val previousX = points[i - 2].toDouble()
                val cross = previousX * points[i + 2] - x.toDouble() * points[i - 1]
                twiceArea += cross
                moment += (x + previousX) * cross
            }
            if (!left.isFinite() || !right.isFinite()) return 0f
            val midpoint = (left + right) / 2f
            val centroid = if (abs(twiceArea) < .001) midpoint else (moment / (3 * twiceArea)).toFloat()
            val digits = text.all(Char::isDigit)
            val center = midpoint + (centroid - midpoint) * if (digits) .60f else .30f
            val limit = if (digits) .085f else .045f
            return ((paint.measureText(text) / 2f - center) / EM).coerceIn(-limit, limit)
        }
    }

    fun shift(text: String, face: Typeface?, sizePx: Float): Float {
        if (text.length !in 1..4 || ':' in text || text.isBlank()) return 0f
        return positions.get(Key(text, face ?: Typeface.DEFAULT)) * sizePx
    }
}
