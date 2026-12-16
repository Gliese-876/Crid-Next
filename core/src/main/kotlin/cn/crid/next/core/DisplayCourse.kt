package cn.crid.next.core

import java.time.LocalDate
import java.time.LocalTime

/** Connected time intervals in a date- and start-sorted agenda. Adjacent meetings stay separate. */
fun List<Occurrence>.timeBands(): List<IntRange> {
    if (isEmpty()) return emptyList()
    val result = mutableListOf<IntRange>()
    var first = 0
    var end = this[0].end
    for (index in 1 until size) {
        val event = this[index]
        if (event.date != this[first].date || event.start >= end) {
            result += first until index
            first = index
            end = event.end
        } else end = maxOf(end, event.end)
    }
    result += first until size
    return result
}

/** Use the displayed date, including on make-up days. End times are exclusive. */
fun Occurrence.isInProgress(date: LocalDate, now: LocalTime): Boolean =
    isActual && this.date == date && start <= now && now < end

/** Joining consecutive period cards must not turn their intervening break into class time. */
fun DisplayCourse.isInProgress(date: LocalDate, now: LocalTime): Boolean =
    occurrences.any { it.isInProgress(date, now) }

/** During an internal break the next meeting starts later than the beginning of its card. */
fun DisplayCourse.upcoming(date: LocalDate, now: LocalTime): Occurrence? {
    if (!isActual || representative.date != date || representative.end <= now) return null
    if (representative.start > now) return representative
    var next: Occurrence? = null
    for (item in occurrences) {
        if (item.isInProgress(date, now)) return null
        if (item.isActual && item.date == date && item.start > now && (next == null || item.start < next.start)) {
            next = item
        }
    }
    return next
}

/**
 * A course card at one position on the displayed day. The underlying teaching
 * records stay intact so that each teacher, room and week remains attributable.
 */
data class DisplayCourse(
    val occurrences: List<Occurrence>,
    private val projectedRepresentative: Occurrence? = null,
) {
    init { require(occurrences.isNotEmpty()) }

    /** A contiguous card uses a display-only time span; occurrences retain the source records. */
    val representative: Occurrence = projectedRepresentative ?: occurrences.singleOrNull()
        ?: occurrences.minWithOrNull(representativeOrder)!!
    internal val normalizedName: String = representative.course.identityKey()
    val isActual: Boolean = occurrences.any { it.isActual }
    val weeks: List<Int> = run {
        val first = occurrences.first()
        when {
            first.lesson.date == null && occurrences.all { it.lesson.date == null && it.lesson.weeks == first.lesson.weeks } ->
                first.lesson.weeks.orderedWeeks()
            first.lesson.date != null && occurrences.all { it.lesson.date != null && it.week == first.week } -> listOf(first.week)
            else -> buildSet {
                occurrences.forEach { if (it.lesson.date != null) add(it.week) else addAll(it.lesson.weeks) }
            }.sorted()
        }
    }
}

private val representativeOrder = compareBy<Occurrence> { !it.isActual }
    .thenBy { OccurrenceStatus.OUT_OF_WEEK in it.statuses }
    .thenBy { it.lesson.weeks.minOrNull() ?: it.week }
    .thenBy { it.course.name }
    .thenBy { it.lesson.teacher }
    .thenBy { it.lesson.location }

private data class DisplaySlot(
    val course: String,
    val date: java.time.LocalDate,
    val start: java.time.LocalTime,
    val end: java.time.LocalTime,
)

private val displayOrder =
    compareBy<DisplayCourse> { it.representative.date }
        .thenBy { it.representative.start }
        .thenBy { !it.isActual }
        .thenBy { !it.representative.course.isExam }
        .thenBy { it.representative.end }
        .thenBy { it.normalizedName }

private data class TeachingContext(
    val course: String,
    val date: java.time.LocalDate,
    val statuses: Set<OccurrenceStatus>,
    val weeks: List<Int>,
    val weekday: Int,
    val fixedDate: String?,
    val teacher: String,
    val location: String,
    val note: String,
    val holiday: String?,
)

private fun teachingContext(item: Occurrence, name: String): TeachingContext = TeachingContext(
    name, item.date, item.statuses, item.lesson.weeks.orderedWeeks(),
    item.lesson.weekday, item.lesson.date, item.lesson.teacher, item.lesson.location, item.lesson.note, item.holidayName,
)

private fun DisplayCourse.singleVisibleContext(): TeachingContext? {
    var context: TeachingContext? = null
    for (item in occurrences) {
        if (item.statuses != representative.statuses) continue
        val next = teachingContext(item, normalizedName)
        if (context != null && context != next) return null
        context = next
    }
    return context
}

private data class Continuation(val context: TeachingContext, val nextPeriod: Int)

private fun Occurrence.usesPeriods(): Boolean = lesson.startPeriod != null && lesson.endPeriod != null &&
    lesson.startTime == null && lesson.endTime == null

/** Consecutive period numbers establish a continuous class; nearby clock times alone do not. */
private fun joinConsecutivePeriods(courses: List<DisplayCourse>): List<DisplayCourse> {
    if (courses.size < 2) return courses
    val joined = mutableListOf<DisplayCourse>()
    val continuations = mutableMapOf<Continuation, java.util.TreeSet<Int>>()
    courses.sortedWith(displayOrder).forEach { next ->
        val second = next.representative
        val context = if (second.usesPeriods()) next.singleVisibleContext() else null
        val candidates = if (context != null) continuations[Continuation(context, second.lesson.startPeriod!!)] else null
        val index = candidates?.descendingIterator()?.asSequence()?.firstOrNull { !joined[it].representative.end.isAfter(second.start) }
        val targetIndex = index ?: joined.size
        if (index == null) joined += next
        else {
            candidates.remove(index)
            val previous = joined[index]
            val first = previous.representative
            joined[index] = DisplayCourse(
                previous.occurrences + next.occurrences,
                first.copy(end = second.end, lesson = first.lesson.copy(endPeriod = second.lesson.endPeriod)),
            )
        }
        if (context != null) continuations.getOrPut(Continuation(context, second.lesson.endPeriod!! + 1)) { java.util.TreeSet() }.add(targetIndex)
    }
    return joined
}

/**
 * Merge appearances of one named course without changing teaching records.
 * Consecutive periods with the same teaching context share one card, including
 * their internal break. Other weeks may share an overlapping current card but
 * cannot extend its time range. Independent teaching records remain intact.
 */
fun displayCourses(occurrences: List<Occurrence>): List<DisplayCourse> {
    if (occurrences.isEmpty()) return emptyList()
    if (occurrences.size == 1) return listOf(DisplayCourse(listOf(occurrences.single())))
    // A day of distinct subjects has no slots or adjacent periods to combine.
    val names = HashSet<String>(occurrences.size)
    if (occurrences.all { names.add(it.course.identityKey()) }) {
        return occurrences.mapTo(ArrayList(occurrences.size)) { DisplayCourse(listOf(it)) }
            .apply { sortWith(displayOrder) }
    }
    val exactSlots = occurrences.groupBy {
        DisplaySlot(it.course.identityKey(), it.date, it.start, it.end)
    }.values.map { DisplayCourse(it) }
    val (current, otherWeeks) = exactSlots.partition { course ->
        course.occurrences.any { OccurrenceStatus.OUT_OF_WEEK !in it.statuses }
    }
    val joined = joinConsecutivePeriods(current).sortedWith(displayOrder)
    if (otherWeeks.isEmpty()) return joined
    val projected = joined.toMutableList()
    val sameCourse = mutableMapOf<Pair<String, java.time.LocalDate>, MutableList<Int>>()
    projected.forEachIndexed { index, course -> sameCourse.getOrPut(course.normalizedName to course.representative.date) { mutableListOf() }.add(index) }
    joinConsecutivePeriods(otherWeeks).sortedWith(
        compareBy<DisplayCourse> { it.weeks.firstOrNull() ?: it.representative.week }
            .then(displayOrder)
    ).forEach { other ->
        val key = other.normalizedName to other.representative.date
        val candidates = sameCourse.getOrPut(key) { mutableListOf() }
        val candidate = candidates.firstOrNull { index ->
            val existing = projected[index]
            val first = existing.representative
            val second = other.representative
            first.start < second.end && second.start < first.end && !weeksOverlap(existing.weeks, other.weeks)
        }
        if (candidate == null) {
            candidates += projected.size
            projected += other
        }
        else projected[candidate] = DisplayCourse(projected[candidate].occurrences + other.occurrences, projected[candidate].representative)
    }
    return projected.sortedWith(displayOrder)
}
