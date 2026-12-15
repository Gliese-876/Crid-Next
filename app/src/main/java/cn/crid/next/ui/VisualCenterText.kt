package cn.crid.next.ui

import android.graphics.Paint
import android.graphics.Rect
import android.graphics.Typeface
import androidx.compose.foundation.layout.RowScope
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.AlignmentLine
import androidx.compose.ui.layout.FirstBaseline
import androidx.compose.ui.layout.HorizontalAlignmentLine
import androidx.compose.ui.layout.LastBaseline
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalFontFamilyResolver
import androidx.compose.ui.text.TextLayoutResult
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontSynthesis
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.TextUnit
import kotlin.math.roundToInt

private val InkTop = HorizontalAlignmentLine { first, second -> minOf(first, second) }
private val InkBottom = HorizontalAlignmentLine { first, second -> maxOf(first, second) }

/** Align a text group by its visible glyphs; non-text controls retain their geometric center. */
internal fun RowScope.alignByVisualCenter(modifier: Modifier = Modifier): Modifier = modifier.alignBy { measured ->
    val top = measured[InkTop]
    val bottom = measured[InkBottom]
    if (top == AlignmentLine.Unspecified || bottom == AlignmentLine.Unspecified) measured.measuredHeight / 2
    else ((top + bottom) / 2f).roundToInt()
}

/** Center a label inside an existing native control slot without changing that slot's size. */
internal fun Modifier.centerVisualText(): Modifier = layout { measurable, constraints ->
    val placeable = measurable.measure(constraints)
    val top = placeable[InkTop]
    val bottom = placeable[InkBottom]
    val offset = if (top == AlignmentLine.Unspecified || bottom == AlignmentLine.Unspecified) 0
        else ((placeable.height - top - bottom) / 2f).roundToInt()
    // Inherited alignment lines follow the child's placement, including the native baselines.
    layout(placeable.width, placeable.height) { placeable.placeRelative(0, offset) }
}

// The two moving week pages share numbers and times. Keep only small ink rectangles
// for this screen, with the resolved font and size in the key for accessibility changes.
private data class DigitKey(val text: String, val typeface: Typeface, val size: Float)
private class DigitBounds : android.util.LruCache<DigitKey, Rect>(96) {
    override fun create(key: DigitKey): Rect {
        val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply { typeface = key.typeface; textSize = key.size }
        return Rect().also { paint.getTextBounds(key.text, 0, key.text.length, it) }
    }
}
private val LocalDigits = staticCompositionLocalOf<DigitBounds?> { null }

@Composable
internal fun WithTimetableDigits(content: @Composable () -> Unit) {
    CompositionLocalProvider(LocalDigits provides remember { DigitBounds() }, content = content)
}

/**
 * Native Material Text with invisible glyph-bound alignment lines. Its own onTextLayout supplies
 * the actual first and last rendered line ranges; text layout, placement and baselines are unchanged.
 * Columns and native buttons propagate the combined bounds to alignByVisualCenter automatically.
 */
@Composable
internal fun VisualCenterText(
    text: String,
    modifier: Modifier = Modifier,
    color: Color = Color.Unspecified,
    fontSize: TextUnit = TextUnit.Unspecified,
    fontWeight: FontWeight? = null,
    textAlign: TextAlign? = null,
    lineHeight: TextUnit = TextUnit.Unspecified,
    overflow: TextOverflow = TextOverflow.Clip,
    softWrap: Boolean = true,
    maxLines: Int = Int.MAX_VALUE,
    minLines: Int = 1,
    style: TextStyle = LocalTextStyle.current,
    centerInk: Boolean = false,
    onTextLayout: ((TextLayoutResult) -> Unit)? = null,
) {
    val effectiveStyle = LocalTextStyle.current.merge(style).merge(
        color = color, fontSize = fontSize, fontWeight = fontWeight,
        textAlign = textAlign ?: TextAlign.Unspecified, lineHeight = lineHeight,
    )
    val typeface by LocalFontFamilyResolver.current.resolve(
        effectiveStyle.fontFamily, effectiveStyle.fontWeight ?: FontWeight.Normal,
        effectiveStyle.fontStyle ?: FontStyle.Normal, effectiveStyle.fontSynthesis ?: FontSynthesis.All,
    )
    val textSize = with(LocalDensity.current) { effectiveStyle.fontSize.toPx() }
    val shift = if (centerInk || textAlign == TextAlign.Center) remember(text, typeface, textSize) {
        OpticalAlignment.shift(text, typeface as Typeface, textSize).roundToInt()
    } else 0
    // A single line of digits and colons has no wrapping or ellipsis to resolve.
    // Supplying no callback keeps Compose's simpler, reusable plain-text layout.
    val fixedDigits = onTextLayout == null && maxLines == 1 && overflow == TextOverflow.Clip &&
        text.all { it in '0'..'9' || it == ':' }
    val digits = if (fixedDigits && text.isNotEmpty()) LocalDigits.current else null
    if (digits != null) {
        val bounds = remember(digits, text, typeface, textSize) {
            digits.get(DigitKey(text, typeface as Typeface, textSize))
        }
        Text(text, modifier.layout { measurable, constraints ->
            val label = measurable.measure(constraints)
            val baseline = label[FirstBaseline]
            val lines = mapOf<AlignmentLine, Int>(InkTop to baseline + bounds.top, InkBottom to baseline + bounds.bottom)
            layout(label.width, label.height, lines) { label.place(shift, 0) }
        }, style = effectiveStyle, softWrap = softWrap, maxLines = 1, minLines = minLines)
        return
    }
    val ink = remember(text, typeface, textSize) {
        TextInkBounds(text, Paint(Paint.ANTI_ALIAS_FLAG).apply {
            this.typeface = typeface as Typeface
            this.textSize = textSize
        })
    }
    Text(text, modifier.layout { measurable, constraints ->
        val placeable = measurable.measure(constraints)
        val lines: Map<AlignmentLine, Int> = if (ink.hasInk) mapOf(
            InkTop to (placeable[FirstBaseline] + ink.topOffset).roundToInt(),
            InkBottom to (placeable[LastBaseline] + ink.bottomOffset).roundToInt(),
        ) else emptyMap()
        layout(placeable.width, placeable.height, lines) { placeable.place(shift, 0) }
    }, style = effectiveStyle, overflow = overflow, softWrap = softWrap, maxLines = maxLines, minLines = minLines,
        onTextLayout = if (fixedDigits) null else { result -> ink.update(result); onTextLayout?.invoke(result) })
}

private class TextInkBounds(private val text: String, private val paint: Paint) {
    private val bounds = Rect().also { paint.getTextBounds(text, 0, text.length, it) }
    var hasInk by mutableStateOf(text.isNotBlank())
        private set
    var topOffset by mutableFloatStateOf(bounds.top.toFloat())
        private set
    var bottomOffset by mutableFloatStateOf(bounds.bottom.toFloat())
        private set

    // These values are read only during measurement, so changed wrapping requests remeasurement.
    fun update(layout: TextLayoutResult) {
        fun hasVisibleInk(line: Int) =
            layout.getLineStart(line) < layout.getLineEnd(line, visibleEnd = true) || layout.isLineEllipsized(line)
        var first = 0
        while (first < layout.lineCount && !hasVisibleInk(first)) first++
        hasInk = first < layout.lineCount
        if (!hasInk) return
        var last = layout.lineCount - 1
        while (last > first && !hasVisibleInk(last)) last--
        measureLine(layout, first)
        topOffset = layout.getLineBaseline(first) + bounds.top - layout.firstBaseline
        if (last != first) measureLine(layout, last)
        bottomOffset = layout.getLineBaseline(last) + bounds.bottom - layout.lastBaseline
    }

    private fun measureLine(layout: TextLayoutResult, line: Int) {
        val start = layout.getLineStart(line)
        val end = layout.getLineEnd(line, visibleEnd = true)
        if (layout.isLineEllipsized(line)) {
            val visible = text.substring(start, end) + "…"
            paint.getTextBounds(visible, 0, visible.length, bounds)
        } else paint.getTextBounds(text, start, end, bounds)
    }
}
