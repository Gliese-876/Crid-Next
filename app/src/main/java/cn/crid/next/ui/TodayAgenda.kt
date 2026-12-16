package cn.crid.next.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.rememberScrollState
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
import cn.crid.next.core.timeBands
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

private val progressSpace = 6.dp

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
        items.timeBands().groupBy { todayPeriod(items[it.first].start) to todayPeriod(items[it.last].start) }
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
        val available = maxWidth
        val minimum = maxOf(148.dp * density.fontScale.coerceAtLeast(1f), axisWidth * 2 + 12.dp)
        val widths = remember(groups, available, minimum, axisWidth) {
            MutableList(items.size) { available - axisWidth - 8.dp }.apply {
                groups.values.flatten().forEach { band ->
                    if (band.first != band.last) {
                        val width = maxOf(minimum, (available + 8.dp) / (band.last - band.first + 1) - 8.dp)
                        band.forEach { this[it] = width }
                    }
                }
            }
        }
        // Keep measured layouts in TextMeasurer so font resolution and density invalidate them.
        val heights = remember(agenda, labels, widths, sizing, current, titleStyle, detailStyle, measurer, gapPixels) {
            val content = labels.mapIndexed { index, fields ->
                val contentWidth = with(density) { widths[index].roundToPx() - 2 * 12.dp.roundToPx() }.coerceAtLeast(1)
                val constraints = Constraints(maxWidth = contentWidth)
                fun detailHeight(value: String?) = if (value == null) 0 else
                    gapPixels + measurer.measure(value, style = detailStyle, constraints = constraints).size.height
                val mark = items[index].mark != null
                val titleWidth = (contentWidth - if (mark) symbolSpace else 0).coerceAtLeast(1)
                val title = measurer.measure(fields.title, style = if (items[index] in current) activeStyle else titleStyle,
                    constraints = Constraints(maxWidth = titleWidth)).size.height
                sizing.verticalPaddingPixels(items[index].durationMinutes.toInt()) * 2 +
                    maxOf(title, if (mark) with(density) { 18.dp.roundToPx() } else 0) +
                    detailHeight(fields.room) + detailHeight(fields.teacher) +
                    if (items[index] in current) with(density) { progressSpace.roundToPx() } else 0
            }
            todayAgendaHeights(spans,
                content, density.density, density.fontScale, reference)
        }
        val card: @Composable (Int, Modifier) -> Unit = { i, frame ->
            val event = items[i]
            val active = event in current
            TodayCourseRow(event, labels[i], i, text, active, selectedOrigin, onSelect,
                frame.height(with(density) { heights[i].toDp() }), if (active) activeStyle else titleStyle, detailStyle,
                with(density) { sizing.verticalPaddingPixels(event.durationMinutes.toInt()).toDp() }, gap)
        }
        val ink = MaterialTheme.colorScheme.onSurfaceVariant
        Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(12.dp)) {
            groups.forEach { (parts, bands) ->
                val (period, lastPeriod) = parts
                val sharedHeading = period == lastPeriod
                val frame = if (sharedHeading) Modifier.testTag("today_period_${period.id}") else Modifier
                Column(frame.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                    if (sharedHeading) {
                        PeriodHeading(period, text, if (bands.first().count() == 1) axisWidth + 8.dp else 6.dp)
                    }
                    Column(Modifier.fillMaxWidth(), verticalArrangement = Arrangement.spacedBy(8.dp)) {
                        for (band in bands) {
                            if (band.first == band.last) {
                                val i = band.first
                                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    Column(Modifier.width(axisWidth).height(with(density) { heights[i].toDp() }).testTag("agenda_time_$i"),
                                        verticalArrangement = Arrangement.SpaceBetween, horizontalAlignment = Alignment.CenterHorizontally) {
                                        Text(items[i].start.toString(), Modifier.testTag("agenda_start_$i"), style = timeStyle, color = ink)
                                        Text(items[i].end.toString(), Modifier.testTag("agenda_end_$i"), style = timeStyle, color = ink)
                                    }
                                    card(i, Modifier.weight(1f))
                                }
                            } else {
                                Row(Modifier.fillMaxWidth().horizontalScroll(rememberScrollState()),
                                    horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                                    for (i in band) {
                                        val event = items[i]
                                        val part = todayPeriod(event.start)
                                        val header = if (sharedHeading) Modifier else Modifier.testTag("today_period_${part.id}")
                                        Column(header.width(widths[i]), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                                            if (!sharedHeading) PeriodHeading(part, text, 6.dp)
                                            Row(Modifier.testTag("agenda_time_$i").padding(start = 6.dp)) {
                                                Text(event.start.toString(), Modifier.testTag("agenda_start_$i"), style = timeStyle, color = ink)
                                                Text(" – ", style = timeStyle, color = ink)
                                                Text(event.end.toString(), Modifier.testTag("agenda_end_$i"), style = timeStyle, color = ink)
                                            }
                                            card(i, Modifier.fillMaxWidth())
                                        }
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun PeriodHeading(period: TodayPeriod, text: UiText, inset: Dp) {
    Text(period.label(text), style = MaterialTheme.typography.labelLarge, fontWeight = FontWeight.Bold,
        color = MaterialTheme.colorScheme.primary,
        modifier = Modifier.padding(start = inset).testTag("period_heading_${period.id}").semantics { heading() })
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
        .clip(RoundedCornerShape(radius)).courseTileBackground(palette, highlight, radius, out, holiday,
            occurrence.takeIf { ongoing }, showProgressDot = false)
        .clickable(onClick = hapticClick { origin.capture(); onSelect(occurrence, origin) }).semantics {
            contentDescription = description
            if (ongoing) stateDescription = text.inProgressLabel(occurrence.course.isExam)
        }
        .padding(horizontal = 12.dp, vertical = verticalPadding)
        .padding(bottom = if (ongoing) progressSpace else 0.dp),
        verticalArrangement = Arrangement.spacedBy(gap, Alignment.CenterVertically)) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(6.dp)) {
            EventTitle(labels.title, occurrence.mark, text, titleStyle, Modifier.weight(1f).testTag("agenda_name_$index"),
                color = palette.content, trailing = true)
        }
        if (labels.room != null) Text(labels.room, Modifier.fillMaxWidth().testTag("course_location"),
            style = detailStyle, color = palette.content)
        if (labels.teacher != null) Text(labels.teacher, Modifier.fillMaxWidth().testTag("course_teacher"),
            style = detailStyle, color = palette.content)
    }
}
