package cn.crid.next.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.crid.next.core.OccurrenceStatus
import cn.crid.next.core.courseLocationSpacing
import cn.crid.next.core.courseNameSpacing
import cn.crid.next.core.courseTextSpacing

private data class TileText(val title: String, val room: String, val teacher: String, val description: String)

private fun TimetableGroup.tileText(text: UiText, out: Boolean, rest: Boolean): TileText {
    val first = representative
    val status = buildString {
        if (out) append(text.t("，非本周", ", not this week"))
        if (rest) append(text.t("，休假不上课", ", cancelled for holiday"))
    }
    if (courses.size == 1) {
        val name = courseNameSpacing(first.course.name)
        val makeup = if (OccurrenceStatus.MAKEUP in first.statuses) text.t("，调休补课", ", make-up class") else ""
        val exam = first.course.isExam
        val seat = if (exam) first.lesson.examSeat()?.let(text::seatLabel) else null
        val description = if (exam) "${text.examLabel()} · $name" else name
        return TileText(name, courseLocationSpacing(first.lesson.location), seat ?: courseTextSpacing(first.lesson.teacher),
            "$description ${first.start}–${first.end}$status$makeup")
    }
    val exam = first.course.isExam
    val items = previewOrder.map { it.representative }
    val names = items.map {
        val name = courseNameSpacing(it.course.name)
        if (exam && !it.course.isExam) text.t("课程 · ", "Class · ", "課程 · ") + name else name
    }.distinct()
    val summary = if (exam) text.t("，含考试，共 ${courses.size} 项安排", ", ${courses.size} events including an exam", "，含考試，共 ${courses.size} 項安排")
        else if (hasConflict) text.t("，$conflictCourseCount 门同时段课程", ", $conflictCourseCount overlapping classes")
        else text.t("，${courses.size} 门课程，点击查看安排", ", ${courses.size} courses. Open arrangements")
    return TileText(
        names.joinToString(" / "),
        items.map { courseLocationSpacing(it.lesson.location) }.filter(String::isNotBlank).distinct().joinToString(" / "),
        items.map { courseTextSpacing(it.lesson.teacher) }.filter(String::isNotBlank).distinct().joinToString(" / "),
        names.joinToString(if (text.isEnglish) ", " else "、") + summary + status,
    )
}

/** A stacked pair needs explicit start times because its vertical positions no longer imply them. */
@Composable
internal fun WeekEventBlock(
    group: TimetableGroup, text: UiText, width: Dp, height: Dp, measurer: TextMeasurer,
    modifier: Modifier, selectedOrigin: ModalOrigin?, onClick: (TimetableGroup, ModalOrigin) -> Unit,
) {
    val mixed = group.courses.size > 1 && group.courses.any { it.representative.course.isExam } &&
        group.courses.any { !it.representative.course.isExam }
    val sideBySide = width >= 112.dp
    if (!mixed || (!sideBySide && height < 100.dp * LocalDensity.current.fontScale.coerceAtLeast(1f))) {
        // A short collision opens a chooser with separate rows instead of two undersized targets.
        WeekCourseTile(group, text, width, height, measurer, modifier, selectedOrigin) { onClick(group, it) }
        return
    }
    val parts = remember(group) {
        val (exams, classes) = group.courses.partition { it.representative.course.isExam }
        listOf(TimetableGroup(exams), TimetableGroup(classes))
    }
    val gap = 2.dp
    if (sideBySide) {
        Row(modifier.width(width).height(height), horizontalArrangement = Arrangement.spacedBy(gap)) {
            parts.forEach { part ->
                WeekCourseTile(part, text, (width - gap) / 2, height, measurer, Modifier.weight(1f), selectedOrigin) {
                    onClick(part, it)
                }
            }
        }
    } else {
        Column(modifier.width(width).height(height), verticalArrangement = Arrangement.spacedBy(gap)) {
            parts.forEach { part ->
                WeekCourseTile(part, text, width, (height - gap) / 2, measurer, Modifier.weight(1f), selectedOrigin,
                    showTime = true) { onClick(part, it) }
            }
        }
    }
}

/** The shared axis already provides both dimensions, so tiles need no subcomposition to measure themselves. */
@Composable
internal fun WeekCourseTile(
    group: TimetableGroup, text: UiText, width: Dp, height: Dp, measurer: TextMeasurer,
    modifier: Modifier, selectedOrigin: ModalOrigin?, showTime: Boolean = false, onClick: (ModalOrigin) -> Unit,
) {
    val origin = rememberModalOrigin()
    val highlight = rememberCourseHighlight(selectedOrigin === origin)
    val grouped = group.courses.size > 1
    fun has(status: OccurrenceStatus) = if (grouped) group.occurrences.all { status in it.statuses }
        else status in group.representative.statuses
    val out = has(OccurrenceStatus.OUT_OF_WEEK)
    val rest = has(OccurrenceStatus.HOLIDAY)
    val palette = courseTilePalette(group.representative.course, out, rest)
    val badge = group.representative.badge?.takeIf { it == EventBadgeKind.EXAM || has(OccurrenceStatus.MAKEUP) }
    val labels = remember(group, text, showTime) {
        val fields = group.tileText(text, out, rest)
        if (showTime) fields.copy(room = group.start.toString(), teacher = fields.room) else fields
    }
    val radius = if (width < 64.dp) 8.dp else 12.dp
    val frame = modifier.fillMaxWidth().height(height).modalOrigin(origin).clip(RoundedCornerShape(radius))
        .courseTileBackground(palette, highlight, radius, out, rest)
        .examPattern(badge == EventBadgeKind.EXAM)
        .clickable(onClick = hapticClick { origin.capture(); onClick(origin) })
        .semantics { contentDescription = labels.description }
    TileContent(labels, palette.content, width, height, measurer, frame, group.takeIf { grouped }, text, badge)
}

@Composable
private fun TileContent(
    labels: TileText, color: Color, width: Dp, height: Dp, measurer: TextMeasurer, modifier: Modifier, group: TimetableGroup?,
    text: UiText, badge: EventBadgeKind?,
) {
    val density = LocalDensity.current
    val narrow = width < 88.dp
    val inset = if (narrow) 3.dp else 8.dp
    val typography = MaterialTheme.typography
    val title = typography.bodyMedium.copy(fontSize = if (narrow) 11.sp else 14.sp,
        lineHeight = if (narrow) 14.sp else 18.sp, fontWeight = FontWeight.Bold)
    val detail = typography.bodySmall.copy(fontSize = if (narrow) 10.sp else 12.sp, lineHeight = if (narrow) 13.sp else 16.sp)
    val textWidth = with(density) { (width.roundToPx() - 2 * inset.roundToPx()).coerceAtLeast(1) }
    val constraints = Constraints(maxWidth = textWidth)
    fun lineCount(value: String, style: TextStyle) =
        if (value.isBlank()) 0 else measurer.measure(value, style, constraints = constraints).lineCount
    val titleHeight = with(density) { title.lineHeight.toDp().value }
    val detailHeight = with(density) { detail.lineHeight.toDp().value }
    val footer = if (group == null) 0f else with(density) { 12.sp.toDp().value.coerceAtLeast(11f) + 3f }
    val compactBadge = width < 72.dp * density.fontScale
    val badgeHeight = if (badge != null) eventBadgeHeight(compactBadge).value + 3f else 0f
    val available = height.value - 10f - footer - badgeHeight
    val titleLines = lineCount(labels.title, title)
    val roomLines = if (badge != null && available < titleHeight + detailHeight + 3f) 0 else lineCount(labels.room, detail)
    // Only lay out a teacher's name when the full name and room leave space for it.
    val roomHeight = if (roomLines == 0) 0f else roomLines * detailHeight + 3f
    val teacherLines = if (available >= titleLines * titleHeight + roomHeight + detailHeight + 3f)
        lineCount(labels.teacher, detail) else 0
    val lines = courseTileLines(titleLines, roomLines, teacherLines, titleHeight, detailHeight, available)
    Column(modifier.padding(horizontal = inset, vertical = 5.dp), verticalArrangement = Arrangement.spacedBy(3.dp)) {
        if (badge != null) EventBadge(badge, text, compactBadge)
        Text(labels.title, Modifier.testTag("course_name"), style = title, maxLines = lines.title, overflow = TextOverflow.Ellipsis, color = color)
        if (lines.location > 0) Text(labels.room, Modifier.testTag("course_location"), style = detail,
            maxLines = lines.location, overflow = TextOverflow.Ellipsis, color = color)
        if (lines.teacher > 0) Text(labels.teacher, Modifier.testTag("course_teacher"), style = detail,
            maxLines = lines.teacher, overflow = TextOverflow.Ellipsis, color = color.copy(alpha = .82f))
        if (group != null) {
            val conflict = group.hasConflict
            Row(Modifier.testTag(if (conflict) "course_conflict" else "course_arrangements"),
                verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(2.dp)) {
                AppGlyph(if (conflict) "overlap" else "plans", color, alignByVisualCenter(Modifier.size(11.dp)))
                VisualCenterText((if (conflict) group.conflictCourseCount else group.courses.size).toString(),
                    modifier = alignByVisualCenter(), fontSize = 10.sp, lineHeight = 12.sp, color = color)
            }
        }
    }
}
