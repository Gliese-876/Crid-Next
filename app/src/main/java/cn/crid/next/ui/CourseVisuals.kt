package cn.crid.next.ui

import androidx.compose.animation.core.Animatable
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.TextAutoSize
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
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Canvas
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.ImageBitmap
import androidx.compose.ui.graphics.ImageShader
import androidx.compose.ui.graphics.Paint
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.sp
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
    Row(Modifier.background(colors.primary, RoundedCornerShape(50))
        .padding(horizontal = 8.dp, vertical = 3.dp),
        horizontalArrangement = Arrangement.spacedBy(5.dp), verticalAlignment = Alignment.CenterVertically) {
        Box(Modifier.size(6.dp).background(colors.onPrimary, RoundedCornerShape(50)))
        Text(text.inProgressLabel(exam), modifier = Modifier.testTag("in_progress"), style = MaterialTheme.typography.labelSmall,
            fontWeight = FontWeight.Bold, color = colors.onPrimary)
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

internal enum class EventBadgeKind { EXAM, MAKEUP }

internal val Occurrence.badge: EventBadgeKind?
    get() = when {
        course.isExam -> EventBadgeKind.EXAM
        OccurrenceStatus.MAKEUP in statuses && isActual -> EventBadgeKind.MAKEUP
        else -> null
    }

@Composable
internal fun eventBadgeHeight(compact: Boolean = false): Dp =
    with(LocalDensity.current) { (if (compact) 11.sp else 16.sp).toDp() } + 4.dp

@Composable
internal fun ExamBadge(text: UiText) = EventBadge(EventBadgeKind.EXAM, text)

@Composable
internal fun EventBadge(kind: EventBadgeKind, text: UiText, compact: Boolean = false) {
    val exam = kind == EventBadgeKind.EXAM
    val label = if (exam) text.examLabel() else text.t("补课", "Make-up", "補課")
    val short = if (exam) text.t("考", "EX") else text.t("补", "↪", "補")
    val accessibility = if (compact) Modifier.semantics { contentDescription = label } else Modifier
    val background = if (exam) Color(0xFFFFE1A3) else Color(0xFFBAEDDF)
    val content = if (exam) Color(0xFF472600) else Color(0xFF00392E)
    Box(Modifier.testTag(if (exam) "exam_badge" else "makeup_badge").then(accessibility).height(eventBadgeHeight(compact))
        .background(background, RoundedCornerShape(if (compact) 4.dp else 6.dp))
        .padding(horizontal = if (compact) 2.dp else 7.dp), contentAlignment = Alignment.Center) {
        Text(if (compact) short else label, color = content,
            autoSize = if (compact) TextAutoSize.StepBased(minFontSize = 6.sp, maxFontSize = 9.sp) else null,
            fontSize = if (compact) 9.sp else 12.sp, lineHeight = if (compact) 11.sp else 16.sp,
            fontWeight = FontWeight.Bold, maxLines = 1, softWrap = false)
    }
}

/** Repeating a two-dot tile keeps the draw cost independent of the exam's duration. */
internal fun Modifier.examPattern(enabled: Boolean = true): Modifier = if (!enabled) this else drawWithCache {
    val width = 11.dp.roundToPx().coerceAtLeast(4)
    val row = 9.dp.roundToPx().coerceAtLeast(4)
    val tile = ImageBitmap(width, row * 2)
    val paint = Paint().apply { color = Color(0xFFB56900).copy(alpha = .26f) }
    val canvas = Canvas(tile)
    canvas.drawCircle(Offset(width * .25f, row * .5f), 1.1.dp.toPx(), paint)
    canvas.drawCircle(Offset(width * .75f, row * 1.5f), 1.1.dp.toPx(), paint)
    val brush = ShaderBrush(ImageShader(tile, TileMode.Repeated, TileMode.Repeated))
    onDrawBehind { drawRect(brush) }
}

internal data class CourseTilePalette(
    val fill: Color,
    val content: Color,
    val outline: Color,
    val hatch: Color,
)

@Composable
internal fun courseTilePalette(course: Course, outOfWeek: Boolean, holiday: Boolean): CourseTilePalette {
    val surface = MaterialTheme.colorScheme.surface
    return remember(course.color, course.name, surface, outOfWeek, holiday) {
        val swatch = CourseColors.swatch(course.color.takeIf { it != 0 } ?: CourseColors.colorFor(course.name),
            dark = surface.luminance() < .4f, outOfWeek = outOfWeek, holiday = holiday, surface = surface.toArgb())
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
    radius: Dp, outOfWeek: Boolean, holiday: Boolean, ongoing: Boolean = false): Modifier {
    val wideColor = currentWindowColorState().active
    val density = LocalDensity.current
    val outline = remember(outOfWeek, density.density) {
        if (outOfWeek) with(density) { Stroke(1.2.dp.toPx(),
            pathEffect = PathEffect.dashPathEffect(floatArrayOf(5.dp.toPx(), 3.dp.toPx()))) } else null
    }
    return drawWithCache {
        val base = courseTileFill(palette, highlight?.value ?: 0f)
        val fillBrush = wideColorBrushFor(if (ongoing) lerp(base, palette.outline, .08f) else base, wideColor)
        val corner = CornerRadius(radius.toPx())
        val stroke = if (ongoing) Stroke(2.dp.toPx()) else null
        onDrawBehind {
            drawRect(fillBrush)
            if (holiday) drawHolidayHatch(palette.hatch)
            if (outline != null) drawRoundRect(palette.outline, cornerRadius = corner, style = outline)
            if (stroke != null && size.minDimension > stroke.width) {
                val inset = stroke.width / 2
                drawRoundRect(palette.content, Offset(inset, inset),
                    Size(size.width - stroke.width, size.height - stroke.width),
                    CornerRadius((corner.x - inset).coerceAtLeast(0f)), style = stroke)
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
