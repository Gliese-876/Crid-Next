package cn.crid.next.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.Canvas
import androidx.compose.material3.LocalContentColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.inset
import java.time.LocalTime
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.height
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.remember
import androidx.compose.material3.MaterialTheme
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.Dp
import cn.crid.next.core.Course
import cn.crid.next.core.CourseColors
import cn.crid.next.core.Lesson
import cn.crid.next.core.Occurrence
import cn.crid.next.core.OccurrenceStatus

internal fun UiText.examLabel() = t("考试", "Exam", "考試")

internal fun UiText.inProgressLabel(exam: Boolean) = if (exam)
    t("正在考试", "Exam in progress", "正在考試") else t("正在上课", "In class", "正在上課")

@Composable
internal fun InProgressBadge(text: UiText, exam: Boolean) {
    val colors = MaterialTheme.colorScheme
    Row(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(7.dp).background(colors.primary, androidx.compose.foundation.shape.CircleShape))
        Text(text.inProgressLabel(exam), modifier = Modifier.testTag("in_progress"),
            style = MaterialTheme.typography.labelMedium, color = colors.primary)
    }
}

/** Only the drawing layer observes the minute tick. The text and its measured width stay cached. */
internal fun courseFraction(start: LocalTime, end: LocalTime, now: LocalTime): Float {
    val length = (end.toSecondOfDay() - start.toSecondOfDay()).coerceAtLeast(1)
    return ((now.toSecondOfDay() - start.toSecondOfDay()).toFloat() / length).coerceIn(0f, 1f)
}

@Composable
internal fun CourseProgress(occurrence: Occurrence, tint: Color, modifier: Modifier) {
    val clock = LocalScheduleClock.current ?: return
    Canvas(modifier) {
        val stroke = (size.minDimension * .105f).coerceAtLeast(2.dp.toPx())
        val progress = courseFraction(occurrence.start, occurrence.end, clock.value.toLocalTime())
        inset(stroke / 2) {
            drawCircle(tint.copy(alpha = .18f), style = Stroke(stroke))
            drawArc(tint, -90f, 360f * progress, false, style = Stroke(stroke, cap = StrokeCap.Round))
        }
    }
}

/** The importer puts the seat on the first line, leaving any subsequent notes intact. */
internal fun Lesson.examSeat(): String? = if (note.startsWith("座位号："))
    note.substringBefore('\n').removePrefix("座位号：").trim().takeIf(String::isNotEmpty) else null

internal fun Lesson.examNotes(): String = if (examSeat() != null) note.substringAfter('\n', "") else note

internal fun Lesson.withExamDetails(seat: String? = examSeat(), notes: String = examNotes()): Lesson {
    val combined = if (seat.isNullOrBlank()) notes else "座位号：$seat" + if (notes.isEmpty()) "" else "\n$notes"
    return copy(note = combined)
}

internal fun UiText.seatLabel(value: String) = t("座位号 $value", "Seat $value", "座位號 $value")

internal fun UiText.examDetailLabel(key: String): String = when (key) {
    "课程代码" -> t(key, "Course code", "課程代碼")
    "考试轮次名称" -> t(key, "Exam session", "考試輪次名稱")
    "类别" -> t(key, "Category", "類別")
    "考核方式" -> t(key, "Assessment", "考核方式")
    "考试方式" -> t(key, "Exam format", "考試方式")
    "考试类型" -> t(key, "Exam type", "考試類型")
    "考场号" -> t(key, "Exam room number", "考場號")
    "上课班号" -> t(key, "Class number", "上課班號")
    else -> key
}

internal enum class EventMark { EXAM, MAKEUP }

internal val Occurrence.mark: EventMark?
    get() = when {
        course.isExam -> EventMark.EXAM
        OccurrenceStatus.MAKEUP in statuses && isActual -> EventMark.MAKEUP
        else -> null
    }

@Composable
internal fun EventSymbol(mark: EventMark, text: UiText, modifier: Modifier = Modifier,
                         tint: Color = LocalContentColor.current, compact: Boolean = false) {
    val exam = mark == EventMark.EXAM
    val label = if (exam) text.examLabel() else text.t("补课", "Make-up", "補課")
    AppGlyph(if (exam) "exam" else "makeup", tint,
        modifier.size(if (compact) 14.dp else 18.dp).testTag(if (exam) "exam_symbol" else "makeup_symbol")
            .semantics { contentDescription = label })
}

/** The symbol belongs to the first visible line, even when a title wraps.
 * Whole-title ink bounds remain available to adjacent native buttons. */
@Composable
internal fun RowScope.EventTitle(
    name: String, mark: EventMark?, text: UiText, style: TextStyle,
    modifier: Modifier = Modifier, color: Color = LocalContentColor.current, symbolColor: Color = color,
    fontWeight: FontWeight? = null, maxLines: Int = Int.MAX_VALUE, overflow: TextOverflow = TextOverflow.Clip,
    trailing: Boolean = false,
) {
    if (mark == null) {
        // Ordinary timetable rows need no extra font lookup or glyph measurement.
        Text(name, modifier, color = color, style = style, fontWeight = fontWeight,
            maxLines = maxLines, overflow = overflow)
        return
    }
    val icon = Modifier.alignBy { (it.measuredHeight + 1) / 2 }
    if (!trailing) EventSymbol(mark, text, modifier = icon, tint = symbolColor)
    VisualCenterText(name, modifier.alignBy(FirstLineInkCenter), color = color, style = style,
        fontWeight = fontWeight, maxLines = maxLines, overflow = overflow)
    if (trailing) EventSymbol(mark, text, modifier = icon, tint = symbolColor)
}

internal data class CourseTilePalette(
    val fill: Color,
    val content: Color,
    val outline: Color,
    val hatch: Color,
)

@Composable
internal fun courseTilePalette(course: Course, outOfWeek: Boolean, holiday: Boolean, ongoing: Boolean = false): CourseTilePalette {
    val surface = MaterialTheme.colorScheme.surface
    return remember(course.color, course.name, course.isExam, surface, outOfWeek, holiday, ongoing) {
        val swatch = CourseColors.swatch(course.color.takeIf { it != 0 } ?: CourseColors.colorFor(course.name),
            dark = surface.luminance() < .4f, outOfWeek = outOfWeek, holiday = holiday, surface = surface.toArgb(),
            ongoing = ongoing, exam = course.isExam)
        val hatch = Color(swatch.hatch)
        CourseTilePalette(Color(swatch.fill), Color(swatch.content), Color(swatch.outline), hatch.copy(alpha = hatch.alpha * .6f))
    }
}

internal fun courseTileFill(palette: CourseTilePalette, highlight: Float = 0f): Color =
    if (highlight <= 0f) palette.fill else lerp(palette.fill, palette.outline, highlight.coerceAtMost(1f) * .08f)

/** Only the pressed tile needs a spring. Keep it alive until the return animation settles. */
@Composable
internal fun rememberCourseHighlight(selected: Boolean): State<Float>? {
    var active by remember { mutableStateOf(false) }
    if (!selected && !active) return null
    val progress = remember { Animatable(0f) }
    LaunchedEffect(selected) {
        active = true
        progress.animateTo(if (selected) 1f else 0f, AppMotion.pageSpring())
        if (!selected) active = false
    }
    return progress.asState()
}

/** Animation invalidates drawing only; text measurement and the course composition stay untouched. */
@Composable
internal fun Modifier.courseTileBackground(palette: CourseTilePalette, highlight: State<Float>?,
    radius: Dp, outOfWeek: Boolean, holiday: Boolean, live: Occurrence? = null, showProgressDot: Boolean = true): Modifier {
    val clock = if (live != null) LocalScheduleClock.current else null
    val wideColor = currentWindowColorState().active
    val density = LocalDensity.current
    val outline = remember(outOfWeek, density.density) {
        if (outOfWeek) with(density) { Stroke(1.2.dp.toPx(),
            pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 3.dp.toPx()))) } else null
    }
    return drawWithCache {
        val base = courseTileFill(palette, highlight?.value ?: 0f)
        val fillBrush = wideColorBrushFor(base, wideColor)
        val corner = CornerRadius(radius.toPx())
        onDrawBehind {
            drawRect(fillBrush)
            if (holiday) drawHolidayHatch(palette.hatch)
            if (outline != null) drawRoundRect(palette.outline, cornerRadius = corner, style = outline)
            if (clock != null && live != null && size.width > 22.dp.toPx() && size.height > 34.dp.toPx()) {
                val elapsed = courseFraction(live.start, live.end, clock.value.toLocalTime())
                val inset = if (size.width < 72.dp.toPx()) 6.dp.toPx() else 14.dp.toPx()
                val from = Offset(inset, size.height - 6.dp.toPx())
                val to = Offset(size.width - inset, from.y)
                val position = from + (to - from) * elapsed
                val ink = palette.content
                drawLine(ink.copy(alpha = .24f), from, to, 2.dp.toPx(), StrokeCap.Round)
                if (elapsed > 0f) drawLine(ink, from, position, 2.dp.toPx(), StrokeCap.Round)
                if (showProgressDot) drawCircle(ink, 2.25.dp.toPx(), position)
            }
        }
    }
}

/** Clip at the call site when a rounded tile, rather than a full date column, is shaded. */
internal fun DrawScope.drawHolidayHatch(color: Color) {
    val spacing = 13.dp.toPx()
    val stroke = 3.dp.toPx()
    var x = -size.height
    while (x < size.width) {
        drawLine(color, Offset(x, size.height), Offset(x + size.height, 0f), strokeWidth = stroke)
        x += spacing
    }
}
