package cn.crid.next.ui

import cn.crid.next.core.Occurrence
import cn.crid.next.core.PreparedSchedule
import java.time.LocalDate
import cn.crid.next.core.Period
import cn.crid.next.core.Semester
import cn.crid.next.core.DisplayCourse
import cn.crid.next.core.TimetableBreakDisplay
import cn.crid.next.core.displayCourses
import java.time.LocalTime
import kotlin.math.abs
import kotlin.math.exp
import kotlin.math.ln1p

/** Count completed local calendar days. Both boundary dates belong to the semester. */
internal class SemesterProgress(term: Semester, today: LocalDate) {
    private val first = LocalDate.parse(term.startDate).toEpochDay()
    val total = LocalDate.parse(term.endDate).toEpochDay() - first + 1
    val elapsed = (today.toEpochDay() - first).coerceIn(0L, total)
    val fraction = elapsed.toFloat() / total
    val percent = elapsed * 100 / total
}

internal data class MinuteSpan(val start: Int, val end: Int) {
    init { require(end > start) }
}

internal fun LocalTime.minuteOfDay() = toSecondOfDay() / 60

internal enum class TimetableBreakKind(val mealMinute: Int) {
    LUNCH(12 * 60 + 30), EVENING(18 * 60);

    fun label(text: UiText) = when (this) {
        LUNCH -> text.t("午休", "Lunch", "午休")
        EVENING -> text.t("晚休", "Dinner", "晚休")
    }
}

internal data class TimetableBreak(val kind: TimetableBreakKind, val span: MinuteSpan)

/** Pick the longest gap around each meal from the semester's class times. */
internal fun timetableBreaks(periods: List<Period>, display: TimetableBreakDisplay): List<TimetableBreak> {
    val kinds = when (display) {
        TimetableBreakDisplay.NONE -> return emptyList()
        TimetableBreakDisplay.LUNCH -> listOf(TimetableBreakKind.LUNCH)
        TimetableBreakDisplay.EVENING -> listOf(TimetableBreakKind.EVENING)
        TimetableBreakDisplay.BOTH -> TimetableBreakKind.entries
    }
    val gaps = periods.sortedBy { it.number }.zipWithNext().mapNotNull { (before, after) ->
        val start = LocalTime.parse(before.end).minuteOfDay()
        val end = LocalTime.parse(after.start).minuteOfDay()
        if (end - start >= 30) MinuteSpan(start, end) else null
    }
    return kinds.mapNotNull { kind ->
        fun distance(span: MinuteSpan) = abs((span.start + span.end) / 2 - kind.mealMinute)
        val span = gaps.filter { distance(it) <= 90 }.minWithOrNull(
            compareByDescending<MinuteSpan> { it.end - it.start }.thenBy(::distance),
        )
        span?.let { TimetableBreak(kind, it) }
    }
}

/** A smooth readable minimum that quickly approaches a time-proportional height. */
internal fun readableCourseHeight(durationMinutes: Int, minimumHeight: Float, pixelsPerMinute: Float, smoothing: Float): Float {
    require(durationMinutes > 0)
    require(minimumHeight.isFinite() && minimumHeight >= 0)
    require(pixelsPerMinute.isFinite() && pixelsPerMinute > 0)
    require(smoothing.isFinite() && smoothing > 0)
    val linear = durationMinutes * pixelsPerMinute.toDouble()
    val minimum = minimumHeight.toDouble()
    // Equivalent to minimum + smoothing * ln(1 + exp((linear - minimum) / smoothing)),
    // without overflow on long lessons or underflow caused by subtracting large values.
    return (maxOf(linear, minimum) + smoothing * ln1p(exp(-abs((linear - minimum) / smoothing)))).toFloat()
}

/** Adjacent weeks often occupy the same time slots. Keep a single axis without retaining course data. */
internal class WeekAxisCache(
    val periods: List<Period>, display: TimetableBreakDisplay, val fontScale: Float, private val density: Float,
) {
    val breaks = timetableBreaks(periods, display)
    val breakInset = 6f
    @Volatile private var last: Pair<Set<MinuteSpan>, TimetableAxis>? = null

    fun resolve(spans: Set<MinuteSpan>): TimetableAxis {
        last?.let { if (it.first == spans) return it.second }
        val axis = TimetableAxis(periods, spans.toList(), 1.12f * fontScale, 5f * fontScale,
            minimumLessonHeight = 52f * fontScale, heightSmoothing = 5f * fontScale,
            minimumHeightStep = 1f / density + .01f, displayedBreaks = breaks.map { it.span },
            minimumBreakHeight = 46f * fontScale + 2 * breakInset)
        last = spans to axis
        return axis
    }
}

/** The visible week and its neighbours share no view state. Preparing an
 * adjacent week must never lock the UI behind a dense set of courses. */
internal class WeekLayoutCache(private val schedule: PreparedSchedule, private val axes: WeekAxisCache,
    private val maximumLanes: Int = 1) {
    class Week(
        val dates: List<LocalDate>,
        val layouts: List<List<TimetableGroup>>,
        val holidays: List<Boolean>,
        val axis: TimetableAxis,
    ) {
        val empty = layouts.all { it.isEmpty() }
    }

    private val recent = object : LinkedHashMap<LocalDate, Week>(6, .75f, true) {
        override fun removeEldestEntry(eldest: MutableMap.MutableEntry<LocalDate, Week>) = size > 5
    }

    fun resolve(first: LocalDate): Week {
        synchronized(recent) { recent[first]?.let { return it } }
        val dates = List(7) { first.plusDays(it.toLong()) }
        val layouts = dates.map { timetableGroups(schedule.occurrences(it), maximumLanes) }
        val axis = axes.resolve(buildSet { layouts.forEach { day -> day.mapTo(this) { it.span } } })
        val week = Week(dates, layouts, dates.map(schedule::isHoliday), axis)
        return synchronized(recent) { recent.getOrPut(first) { week } }
    }
}

/**
 * One axis for every day, with enough space for each final display group's readable card.
 *
 * Both card endpoints stay on their real-time ticks. First, forward constraints reserve
 * readable card heights. A shared time-proportional correction then makes every longer
 * registered span strictly taller than every shorter one, including on different days.
 * Pass the spans produced by timetableGroups(), after same-course lessons are combined.
 */
internal class TimetableAxis(
    periods: List<Period>,
    lessons: List<MinuteSpan>,
    val pixelsPerMinute: Float = 1.6f,
    gapHeight: Float = 6f,
    val minimumLessonHeight: Float = 64f,
    val heightSmoothing: Float = 8f,
    val minimumHeightStep: Float = 1f,
    displayedBreaks: List<MinuteSpan> = emptyList(),
    minimumBreakHeight: Float = 0f,
) {
    private val boundaries: List<Int>
    private data class Segment(val start: Int, val end: Int, val y: Float, val height: Float)
    private val segments: List<Segment>
    val startMinute: Int
    val endMinute: Int
    val height: Float
    val usesUniformFallback: Boolean
    val periodPositions: List<Pair<Float, Float>>

    init {
        require(pixelsPerMinute.isFinite() && pixelsPerMinute > 0)
        require(gapHeight.isFinite() && gapHeight >= 0)
        require(minimumLessonHeight.isFinite() && minimumLessonHeight >= 0)
        require(heightSmoothing.isFinite() && heightSmoothing > 0)
        require(minimumHeightStep.isFinite() && minimumHeightStep > 0)
        require(minimumBreakHeight.isFinite() && minimumBreakHeight >= 0)
        val periodSpans = periods.map { MinuteSpan(LocalTime.parse(it.start).minuteOfDay(), LocalTime.parse(it.end).minuteOfDay()) }
        val distinctLessons = lessons.distinct()
        boundaries = buildSet {
            for (spans in listOf(periodSpans, distinctLessons, displayedBreaks)) {
                for (span in spans) {
                    add(span.start)
                    add(span.end)
                }
            }
        }.sorted()
        startMinute = boundaries.firstOrNull() ?: 480
        endMinute = boundaries.lastOrNull() ?: 480
        val indices = boundaries.withIndex().associate { it.value to it.index }
        val intervals = boundaries.zipWithNext()
        val breakScales = if (displayedBreaks.isEmpty()) emptyMap()
            else displayedBreaks.associateWith { minimumBreakHeight.toDouble() / (it.end - it.start) }
        val occupiedByLesson = BooleanArray(intervals.size) { index ->
            val (start, end) = intervals[index]
            distinctLessons.any { it.start < end && it.end > start }
        }
        val ordinaryHeights = intervals.mapIndexed { index, (start, end) ->
            val occupied = occupiedByLesson[index] || periodSpans.any { it.start < end && it.end > start }
            val naturalHeight = (end - start) * pixelsPerMinute.toDouble()
            val compressedHeight = if (occupied) naturalHeight else minOf(naturalHeight, gapHeight.toDouble())
            // A lesson's endpoints may split the break into several intervals.
            val breakScale = breakScales.entries.firstOrNull { (span, _) -> start >= span.start && end <= span.end }?.value ?: 0.0
            maxOf(compressedHeight, breakScale * (end - start))
        }
        // Edges only point forward in real time. The longest path gives the smallest
        // shared coordinates satisfying both ordinary spacing and every card's height.
        val cardsEndingAt = distinctLessons.groupBy { indices.getValue(it.end) }
        val positions = DoubleArray(boundaries.size)
        var requiredLessonScale = 0.0
        intervals.forEachIndexed { index, _ ->
            var nextY = positions[index] + ordinaryHeights[index]
            cardsEndingAt[index + 1].orEmpty().forEach { span ->
                val requiredHeight = requiredLessonHeight(span).toDouble()
                requiredLessonScale = maxOf(requiredLessonScale, requiredHeight / (span.end - span.start))
                nextY = maxOf(nextY, positions[indices.getValue(span.start)] + requiredHeight)
            }
            positions[index + 1] = nextY
        }

        val durationRanges = distinctLessons.groupBy { it.end - it.start }.toSortedMap().map { (duration, spans) ->
            val heights = spans.map { positions[indices.getValue(it.end)] - positions[indices.getValue(it.start)] }
            Triple(duration, heights.min(), heights.max())
        }
        // Every registered lesson protects its entire interval, so adding lambda to
        // occupied minutes adds exactly lambda * duration to that card. A small margin
        // survives Float rounding and final pixel rounding for near-equal durations.
        // The UI supplies one physical pixel in dp, plus a small rounding allowance.
        val margin = maxOf(minimumHeightStep.toDouble(), (durationRanges.maxOfOrNull { it.third } ?: 0.0) * .00001)
        var correction = 0.0
        durationRanges.forEachIndexed { index, shorter ->
            for (otherIndex in index + 1 until durationRanges.size) {
                val longer = durationRanges[otherIndex]
                correction = maxOf(correction, (shorter.third - longer.second + margin) / (longer.first - shorter.first))
            }
        }
        val correctedHeights = intervals.mapIndexed { index, (start, end) ->
            positions[index + 1] - positions[index] + if (occupiedByLesson[index]) correction * (end - start) else 0.0
        }

        // Adversarial nested, almost-equal spans can demand a large correction. A
        // uniform coefficient is always feasible; prefer it when it produces a shorter
        // whole axis. It still respects every readable minimum and strict duration order.
        val uniformScale = maxOf(
            pixelsPerMinute.toDouble(), minimumHeightStep.toDouble(),
            breakScales.values.maxOrNull() ?: 0.0, requiredLessonScale,
        )
        val uniformHeights = intervals.mapIndexed { index, (start, end) ->
            if (occupiedByLesson[index]) uniformScale * (end - start) else ordinaryHeights[index]
        }
        usesUniformFallback = uniformHeights.sum() < correctedHeights.sum()
        val finalHeights = if (usesUniformFallback) uniformHeights else correctedHeights
        var top = 0.0
        segments = intervals.mapIndexed { index, (start, end) ->
            Segment(start, end, top.toFloat(), finalHeights[index].toFloat()).also { top += finalHeights[index] }
        }
        height = top.toFloat()
        periodPositions = periodSpans.map { y(it.start) to y(it.end) }
    }

    fun y(minute: Int): Float {
        if (minute <= startMinute) return 0f
        if (minute >= endMinute) return height
        val boundary = boundaries.binarySearch(minute)
        val segment = segments[if (boundary >= 0) boundary else -boundary - 2]
        return segment.y + (minute - segment.start).toFloat() / (segment.end - segment.start) * segment.height
    }

    /** Readability constraint: unlike a fixed minimum clamp, every added minute increases it. */
    fun requiredLessonHeight(span: MinuteSpan): Float =
        readableCourseHeight(span.end - span.start, minimumLessonHeight, pixelsPerMinute, heightSmoothing)

    /** Render with this exact height so the card bottom remains aligned with its end tick. */
    fun lessonHeight(span: MinuteSpan): Float = y(span.end) - y(span.start)
}

internal data class TimetableColumns(val contentWidth: Float, val timeWidth: Float, val dayWidth: Float, val gap: Float, val scrolls: Boolean) {
    fun dayLeft(index: Int) = timeWidth + gap + index * (dayWidth + gap)
    fun laneCapacity(fontScale: Float) = ((dayWidth + gap) / (48 * fontScale.coerceAtLeast(1f) + gap)).toInt().coerceAtLeast(1)
}

/** No lane count or font-size decision can expand a normal-width weekly grid. */
internal fun timetableColumns(availableWidth: Float, days: Int, fontScale: Float = 1f): TimetableColumns {
    require(days > 0)
    val scrolls = availableWidth < 272f
    val width = if (scrolls) 272f else availableWidth
    val gap = if (days == 1) 6f else 3f
    val timeWidth = (42f * fontScale.coerceIn(1f, 1.6f)).coerceAtMost(width / 3)
    return TimetableColumns(width, timeWidth, (width - timeWidth - gap * days) / days, gap, scrolls)
}

private val tileOrder = compareBy<DisplayCourse> { !it.isActual }
    .thenBy { !it.representative.course.isExam }
    .thenBy { cn.crid.next.core.OccurrenceStatus.OUT_OF_WEEK in it.representative.statuses }
    .thenBy { it.representative.start }

internal class TimetableGroup(val courses: List<DisplayCourse>, val lane: Int = 0, val lanes: Int = 1) {
    val occurrences = courses.singleOrNull()?.occurrences ?: courses.flatMap { it.occurrences }
    /** The tile and its chooser put exams first, followed by active classes and other weeks. */
    val previewOrder = if (courses.size == 1) courses else courses.sortedBy {
        if (it.representative.course.isExam) 0 else if (it.isActual) 1 else 2
    }
    val representative: Occurrence = courses.minWith(tileOrder).representative
    val start: LocalTime = courses.minOf { it.representative.start }
    val end: LocalTime = courses.maxOf { it.representative.end }
    val span = MinuteSpan(start.minuteOfDay(), end.minuteOfDay())

    /** Geometric stacking alone is not a conflict: both lessons must really occur. */
    val conflictCourseCount = if (courses.size == 1) 0 else countConflicts()
    val hasConflict: Boolean get() = conflictCourseCount > 0

    /** Reuse a lane after its course ends. A crowded group stays a single tappable card. */
    fun inLanes(limit: Int): List<TimetableGroup> {
        if (limit < 2 || courses.size < 2 || !hasConflict) return listOf(this)
        val ends = mutableListOf<LocalTime>()
        val assigned = IntArray(courses.size)
        courses.forEachIndexed { index, course ->
            val item = course.representative
            val free = ends.indexOfFirst { it <= item.start }
            if (free < 0) {
                if (ends.size >= limit) return listOf(this)
                assigned[index] = ends.size
                ends += item.end
            } else {
                assigned[index] = free
                ends[free] = item.end
            }
        }
        return courses.mapIndexed { index, course -> TimetableGroup(listOf(course), assigned[index], ends.size) }
    }

    private fun countConflicts(): Int {
        val overlapping = BooleanArray(courses.size)
        var latest = -1
        var furthest: Occurrence? = null
        // In start order, any other earlier interval still in progress
        // already overlapped the one ending last. Mark each course only once.
        fun visit(index: Int, item: Occurrence) {
            if (!item.isActual) return
            val previous = furthest
            if (previous != null && item.date == previous.date && item.start < previous.end && latest != index) {
                overlapping[latest] = true
                overlapping[index] = true
            }
            if (previous == null || item.date != previous.date || item.end > previous.end) {
                latest = index
                furthest = item
            }
        }

        if (occurrences.size == courses.size) {
            // displayCourses and its exam/class partitions retain date and start order.
            occurrences.forEachIndexed { index, item -> visit(index, item) }
        } else {
            // A combined card may span a real break. Compare the source records.
            val records = ArrayList<IndexedValue<Occurrence>>(occurrences.size)
            courses.forEachIndexed { index, course ->
                for (item in course.occurrences) if (item.isActual) records.add(IndexedValue(index, item))
            }
            records.sortWith(compareBy({ it.value.date }, { it.value.start }))
            for ((index, item) in records) visit(index, item)
        }
        return overlapping.count { it }
    }
}

/** Shared positions stay selectable without widening the grid; only actual overlaps conflict. */
internal fun timetableGroups(items: List<Occurrence>, maximumLanes: Int = 1): List<TimetableGroup> {
    val groups = mutableListOf<MutableList<DisplayCourse>>()
    var groupEnd: LocalTime? = null
    displayCourses(items).forEach { course ->
        val item = course.representative
        val previous = groups.lastOrNull()
        if (previous != null && item.date == previous.first().representative.date && item.start < requireNotNull(groupEnd)) {
            previous += course
            groupEnd = maxOf(requireNotNull(groupEnd), item.end)
        } else {
            groups += mutableListOf(course)
            groupEnd = item.end
        }
    }
    return groups.flatMap { TimetableGroup(it).inLanes(maximumLanes) }
}
