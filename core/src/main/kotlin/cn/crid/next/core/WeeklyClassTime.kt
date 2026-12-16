package cn.crid.next.core

import java.time.Instant
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneId

/** Resolve the actual meetings once per week. Only the clock changes between schedule edits. */
class WeeklyClassTime internal constructor(
    events: List<Occurrence>, periods: List<Period>, zone: ZoneId,
) {
    private data class Span(val start: Long, val end: Long)
    private val intervals: List<Span>
    private val totalSeconds: Long

    init {
        val spans = mutableSetOf<Span>()
        fun add(date: LocalDate, start: LocalTime, end: LocalTime) {
            val from = date.atTime(start).atZone(zone).toEpochSecond()
            val to = date.atTime(end).atZone(zone).toEpochSecond()
            if (from < to) spans += Span(from, to)
        }
        val slots = periods.mapNotNull { period ->
            val start = DataValidator.parseTime(period.start) ?: return@mapNotNull null
            val end = DataValidator.parseTime(period.end) ?: return@mapNotNull null
            period.number to (start to end)
        }
        for (event in events) {
            val lesson = event.lesson
            val first = lesson.startPeriod
            val last = lesson.endPeriod
            // Explicit clock times (including exams) occupy the whole specified interval.
            if (lesson.startTime == null && lesson.endTime == null && first != null && last != null && first < last) {
                for ((number, time) in slots) {
                    if (number in first..last) add(event.date, time.first, time.second)
                }
            } else {
                add(event.date, event.start, event.end)
            }
        }

        val merged = mutableListOf<Span>()
        for (span in spans.sortedBy { it.start }) {
            val previous = merged.lastOrNull()
            if (previous == null || span.start > previous.end) merged.add(span)
            else if (span.end > previous.end) merged[merged.lastIndex] = Span(previous.start, span.end)
        }
        intervals = merged
        totalSeconds = merged.sumOf { it.end - it.start }
    }

    class Progress internal constructor(val elapsedSeconds: Long, val totalSeconds: Long) {
        val fraction: Float get() = if (totalSeconds == 0L) 0f else elapsedSeconds.toFloat() / totalSeconds
        val percent: Long get() = if (totalSeconds == 0L) 0 else elapsedSeconds * 100 / totalSeconds
        val elapsedMinutes: Long get() = elapsedSeconds / 60
        val totalMinutes: Long get() = totalSeconds / 60
    }

    fun progress(at: Instant): Progress {
        val now = at.epochSecond
        var elapsed = 0L
        for (span in intervals) {
            if (now <= span.start) break
            elapsed += minOf(now, span.end) - span.start
        }
        return Progress(elapsed, totalSeconds)
    }
}
