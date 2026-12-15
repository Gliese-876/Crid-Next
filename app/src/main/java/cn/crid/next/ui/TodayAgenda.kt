package cn.crid.next.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import cn.crid.next.core.Occurrence
import cn.crid.next.core.OccurrenceStatus
import cn.crid.next.core.Period
import cn.crid.next.core.courseLocationSpacing
import cn.crid.next.core.courseNameSpacing
import cn.crid.next.core.courseTextSpacing
import java.time.LocalTime
import kotlin.math.floor
import kotlin.math.roundToInt

internal enum class TodayPeriod(val id: String) {
    MORNING("morning"), AFTERNOON("afternoon"), EVENING("evening");

    fun label(text: UiText): String = when (this) {
        MORNING -> text.t("上午", "Morning", "上午")
        AFTERNOON -> text.t("下午", "Afternoon", "下午")
        EVENING -> text.t("晚上", "Evening", "晚上")
    }
}

/** A lesson keeps its complete time span in the section where it starts. */
internal fun todayPeriod(start: LocalTime): TodayPeriod = when {
    start.hour < 12 -> TodayPeriod.MORNING
    start.hour < 18 -> TodayPeriod.AFTERNOON
    else -> TodayPeriod.EVENING
}

/** Use the most common consecutive pair, including its short break but excluding meal breaks. */
internal fun todayReferenceDuration(periods: List<Period>): Int {
    val timed = periods.sortedBy { it.number }.mapNotNull { period ->
        runCatching { period.number to MinuteSpan(LocalTime.parse(period.start).minuteOfDay(),
            LocalTime.parse(period.end).minuteOfDay()) }.getOrNull()
    }
    val pairs = timed.zipWithNext().mapNotNull { (first, second) ->
        val gap = second.second.start - first.second.end
        val shorter = minOf(first.second.end - first.second.start, second.second.end - second.second.start)
        (second.second.end - first.second.start).takeIf { second.first == first.first + 1 && gap in 0..shorter }
    }
    return pairs.groupingBy { it }.eachCount().entries
        .sortedWith(compareByDescending<Map.Entry<Int, Int>> { it.value }.thenBy { it.key }).firstOrNull()?.key
        ?: timed.map { (it.second.end - it.second.start) * 2 }.sorted().let { it.getOrNull(it.size / 2) } ?: 100
}

internal class TodayAgendaScale(val referenceMinutes: Int, val density: Float, fontScale: Float) {
    init { require(referenceMinutes > 0 && density.isFinite() && density > 0 && fontScale.isFinite() && fontScale > 0) }
    private val textScale = fontScale.coerceAtLeast(1f)
    private val minimum = 16f + 60f * textScale
    private val pixelsPerMinute = (24f + 60f * textScale) / referenceMinutes
    private val smoothing = 2f * textScale
    private val referencePixels = naturalPixels(referenceMinutes)

    fun naturalPixels(duration: Int): Int {
        val height = readableCourseHeight(duration, minimum, pixelsPerMinute, smoothing)
        // Long practical sessions stay distinguishable without filling the day with blank space.
        val reference = pixelsPerMinute * referenceMinutes
        val extra = (height - reference).coerceAtLeast(0f)
        val scale = 12f * textScale
        return ((minOf(reference, height) + scale * kotlin.math.ln1p(extra / scale)) * density).roundToInt()
    }

    /** Short lessons compress vertical whitespace only; the reference keeps its original 12 dp. */
    fun verticalPaddingPixels(duration: Int): Int =
        floor(12f * density - maxOf(0, referencePixels - naturalPixels(duration)) / 2f).toInt()
            .coerceIn((8f * density).roundToInt(), (12f * density).roundToInt())
}

/** Reuse the timetable's duration curve while keeping two periods near their original card height. */
internal fun todayAgendaHeights(spans: List<MinuteSpan>, contentHeights: List<Int>, density: Float,
    fontScale: Float, referenceMinutes: Int = 100): List<Int> {
    require(spans.size == contentHeights.size && contentHeights.all { it >= 0 })
    val scale = TodayAgendaScale(referenceMinutes, density, fontScale)
    if (spans.isEmpty()) return emptyList()
    val minimums = spans.indices.groupBy { spans[it].end - spans[it].start }.mapValues { (_, indices) ->
        indices.maxOf { contentHeights[it] }
    }
    val durations = minimums.keys.sorted()
    val heights = IntArray(durations.size)
    // Content stays complete; a one-pixel step preserves duration order after rounding.
    durations.forEachIndexed { index, duration ->
        heights[index] = maxOf(scale.naturalPixels(duration), minimums.getValue(duration),
            if (index == 0) 1 else heights[index - 1] + 1)
    }
    val byDuration = durations.zip(heights.toList()).toMap()
    return spans.map { byDuration.getValue(it.end - it.start) }
}

private data class AgendaLabels(val title: String, val room: String?, val teacher: String?)

private fun Occurrence.agendaLabels(text: UiText): AgendaLabels {
    val room = lesson.location.takeIf { it.isNotBlank() }?.let {
        (if (course.isExam) text.t("考场： ", "Exam room: ", "考場： ") else text.t("地点： ", "Location: ")) +
            courseLocationSpacing(it)
    }
    val seat = if (course.isExam) lesson.examSeat()?.let(text::seatLabel) else null
    return AgendaLabels(
        courseNameSpacing(course.name),
        if (seat == null) room else listOfNotNull(room, seat).joinToString(" · "),
        lesson.teacher.takeIf { it.isNotBlank() }?.let { text.t("教师： ", "Teacher: ") + courseTextSpacing(it) },
    )
}

/** A dedicated day axis compresses clock-time gaps while keeping readable, monotonic course blocks. */
@Composable
internal fun TodayAgenda(agenda: DayAgenda, periods: List<Period>, text: UiText, selectedOrigin: ModalOrigin?,
    current: List<Occurrence> = emptyList(),
    onSelect: (Occurrence, ModalOrigin) -> Unit) {
    val items = agenda.items
    val labels = remember(items, text) { items.map { it.agendaLabels(text) } }
    val spans = remember(items) { items.map { MinuteSpan(it.start.minuteOfDay(), it.end.minuteOfDay()) } }
    val groups = remember(items) {
        TodayPeriod.entries.associateWith { period -> items.indices.filter { todayPeriod(items[it].start) == period } }
    }
    val density = LocalDensity.current
    val reference = remember(periods) { todayReferenceDuration(periods) }
    val sizing = remember(reference, density.density, density.fontScale) { TodayAgendaScale(reference, density.density, density.fontScale) }
    val measurer = rememberTextMeasurer(cacheSize = (items.size * 3 + 1).coerceAtMost(96))
    val titleStyle = MaterialTheme.typography.bodyMedium.copy(fontWeight = FontWeight.SemiBold)
    val activeStyle = titleStyle.copy(fontWeight = FontWeight.Bold)
    val detailStyle = MaterialTheme.typography.bodySmall
    val timeStyle = MaterialTheme.typography.labelMedium.copy(fontFeatureSettings = "tnum")
    // Rounding both gaps up can push a two-line detail block past the smooth height minimum.
    val gapPixels = with(density) { 4.dp.toPx().toInt() }
    val gap = with(density) { gapPixels.toDp() }
    val symbolSpace = with(density) { 24.dp.roundToPx() }
    val timeWidth = measurer.measure("23:59", style = timeStyle).size.width
    val axisWidth = maxOf(54.dp, with(density) { timeWidth.toDp() + 8.dp })
    BoxWithConstraints(Modifier.fillMaxWidth().testTag("today_agenda")) {
        val contentWidth = with(density) { (maxWidth - axisWidth - 8.dp - 24.dp).roundToPx().coerceAtLeast(1) }
        // Keep measured layouts in TextMeasurer so font resolution and density invalidate them.
        val heights = remember(agenda, labels, contentWidth, sizing, current, titleStyle, detailStyle, measurer, gapPixels) {
            val constraints = Constraints(maxWidth = contentWidth)
            fun detailHeight(value: String?) = if (value == null) 0 else
                gapPixels + measurer.measure(value, style = detailStyle, constraints = constraints).size.height
            val content = labels.mapIndexed { index, fields ->
                val mark = items[index].mark != null
                val titleWidth = (contentWidth - if (mark) symbolSpace else 0).coerceAtLeast(1)
                val title = measurer.measure(fields.title, style = if (items[index] in current) activeStyle else titleStyle,
                    constraints = Constraints(maxWidth = titleWidth)).size.height
                sizing.verticalPaddingPixels(items[index].durationMinutes.toInt()) * 2 +
                    maxOf(title, if (mark) with(density) { 18.dp.roundToPx() } else 0) +
                    detailHeight(fields.room) + detailHeight(fields.teacher) +
                    if (items[index] in current) with(density) { 6.dp.roundToPx() } else 0
            }
            todayAgendaHeights(spans,
                content, density.density, density.fontScale, reference)
        }
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            TodayPeriod.entries.forEach { period ->
                val indices = groups.getValue(period)
                if (indices.isEmpty()) return@forEach
                Column(Modifier.fillMaxWidth().testTag("today_period_${period.id}"), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    Text(period.label(text), style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.Bold,
                        color = MaterialTheme.colorScheme.primary,
                        modifier = Modifier.padding(start = axisWidth + 8.dp).testTag("period_heading_${period.id}").semantics { heading() })
                    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        indices.forEach { index ->
                            val occurrence = items[index]
                            val ongoing = occurrence in current
                            val height = with(density) { heights[index].toDp() }
                            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                Column(Modifier.width(axisWidth).height(height).testTag("agenda_time_$index"),
                                    verticalArrangement = Arrangement.SpaceBetween, horizontalAlignment = Alignment.CenterHorizontally) {
                                    Text(occurrence.start.toString(), modifier = Modifier.testTag("agenda_start_$index"), style = timeStyle, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                    Text(occurrence.end.toString(), modifier = Modifier.testTag("agenda_end_$index"), style = timeStyle, color = MaterialTheme.colorScheme.onSurfaceVariant)
                                }
                                TodayCourseRow(occurrence, labels[index], index, text, ongoing, selectedOrigin, onSelect,
                                    Modifier.weight(1f).height(height), if (ongoing) activeStyle else titleStyle, detailStyle,
                                    with(density) { sizing.verticalPaddingPixels(occurrence.durationMinutes.toInt()).toDp() }, gap)
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun TodayCourseRow(occurrence: Occurrence, labels: AgendaLabels, index: Int, text: UiText, ongoing: Boolean, selectedOrigin: ModalOrigin?,
    onSelect: (Occurrence, ModalOrigin) -> Unit, modifier: Modifier, titleStyle: TextStyle, detailStyle: TextStyle,
    verticalPadding: Dp, gap: Dp) {
    val origin = rememberModalOrigin()
    val highlight = rememberCourseHighlight(selectedOrigin === origin)
    val out = OccurrenceStatus.OUT_OF_WEEK in occurrence.statuses
    val holiday = OccurrenceStatus.HOLIDAY in occurrence.statuses
    val palette = courseTilePalette(occurrence.course, out, holiday, ongoing)
    val description = buildString {
        if (occurrence.course.isExam) append(text.examLabel() + " · ")
        append(labels.title)
        append(" ${occurrence.start}–${occurrence.end}")
        if (out) append(text.t("，非本周", "; not this week"))
        if (holiday) append(text.t("，休假不上课", "; cancelled for holiday"))
        if (OccurrenceStatus.MAKEUP in occurrence.statuses) append(text.t("，调休补课", "; make-up class"))
    }
    val radius = CridDimensions.courseCorner
    Column(modifier.testTag("today_course_$index").modalOrigin(origin)
        .clip(RoundedCornerShape(radius)).courseTileBackground(palette, highlight, radius, out, holiday, occurrence.takeIf { ongoing })
        .clickable(onClick = hapticClick { origin.capture(); onSelect(occurrence, origin) }).semantics {
            contentDescription = description
            if (ongoing) stateDescription = text.inProgressLabel(occurrence.course.isExam)
        }
        .padding(horizontal = 12.dp, vertical = verticalPadding), verticalArrangement = Arrangement.spacedBy(gap, Alignment.CenterVertically)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            Text(labels.title, modifier = Modifier.weight(1f).testTag("agenda_name_$index"), style = titleStyle, color = palette.content)
            occurrence.mark?.let { EventSymbol(it, text, palette.content) }
        }
        if (labels.room != null) Text(labels.room, Modifier.fillMaxWidth().testTag("course_location"),
            style = detailStyle, color = palette.content)
        if (labels.teacher != null) Text(labels.teacher, Modifier.fillMaxWidth().testTag("course_teacher"),
            style = detailStyle, color = palette.content)
    }
}
