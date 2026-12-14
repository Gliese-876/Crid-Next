package cn.crid.next.export

import cn.crid.next.core.Semester
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate

class ExportUnitsTest {
    private val semester = Semester("test", "Winter", "2027-12-15", "2028-03-05", 12, emptyList())
    private fun date(value: String) = LocalDate.parse(value)

    @Test fun everyViewCoversTheSameTermOnceAcrossLeapDayAndBothWeekStarts() {
        val first = date(semester.startDate)
        val last = date(semester.endDate)
        val dates = generateSequence(first) { it.plusDays(1) }.takeWhile { it <= last }.toList()
        for (sunday in listOf(false, true)) {
            val startDay = if (sunday) 7 else 1
            for (view in ExportView.entries) {
                val pages = ExportUnits.pages(view, semester, first, last, sunday)
                assertEquals("$view, Sunday start = $sunday", dates, pages.flatMap { it.dates })
                if (view != ExportView.DAY) {
                    assertTrue(pages.flatMap { it.weeks }.all { it.days.size == 7 && it.start.dayOfWeek.value == startDay })
                }
                when (view) {
                    ExportView.DAY -> assertTrue(pages.all { it.from == it.to && it.dates.single() == it.from })
                    ExportView.MONTH -> {
                        assertEquals(4, pages.size)
                        assertEquals(date("2028-02-29"), pages[2].to)
                        assertTrue(pages.all { page -> page.dates.all { it.month == page.from.month } })
                    }
                    ExportView.WEEK -> assertEquals(ExportUnits.weekRange(semester, 1, pages.size, sunday),
                        pages.first().from to pages.last().to)
                    ExportView.SEMESTER -> assertNull(pages.single().weeks.first().days.first())
                }
            }
        }
    }

    @Test fun timelineExpandsForEveryCourseWithoutSplittingOrOverlappingRows() {
        val spans = listOf(ExportTimeline.Span(480, 525, 900f), ExportTimeline.Span(500, 570, 320f), ExportTimeline.Span(570, 615, 440f))
        val axis = ExportTimeline.positions(listOf(480, 500, 525, 570, 615), spans)
        spans.forEach { assertTrue(axis.getValue(it.end) - axis.getValue(it.start) >= it.minimumHeight) }
        assertTrue(axis.values.zipWithNext().all { (a, b) -> b > a })
        assertTrue(axis.getValue(615) > 1300f)
    }

    @Test fun longTitleOnShortLessonCannotOutgrowLongerLessonInAnotherWeek() {
        val first = ExportTimeline.Input(listOf(480, 525, 540, 630), listOf(ExportTimeline.Span(480, 525, 640f), ExportTimeline.Span(540, 630, 100f)))
        val second = ExportTimeline.Input(listOf(480, 570, 600, 645), listOf(ExportTimeline.Span(480, 570, 80f), ExportTimeline.Span(600, 645, 120f)))
        val inputs = listOf(first, second)
        val axes = ExportTimeline.pagePositions(inputs)
        val heights = inputs.flatMapIndexed { index, input -> input.spans.map { span ->
            assertTrue(axes[index].getValue(span.end) - axes[index].getValue(span.start) >= span.minimumHeight)
            (span.end - span.start) to (axes[index].getValue(span.end) - axes[index].getValue(span.start))
        } }
        val shortMaximum = heights.filter { it.first == 45 }.maxOf { it.second }
        val longMinimum = heights.filter { it.first == 90 }.minOf { it.second }
        assertTrue("Duration order is strict across every tile on the page", longMinimum >= shortMaximum + 1f)
    }

    @Test fun timelineKeepsTouchingLessonsOccupiedAndCompressesOnlyEmptyGaps() {
        val boundaries = listOf(450, 480, 500, 525, 570, 600, 630, 690, 750)
        val spans = listOf(ExportTimeline.Span(480, 525, 60f), ExportTimeline.Span(525, 570, 20f),
            ExportTimeline.Span(600, 690, 50f))
        val axis = ExportTimeline.positions(boundaries, spans)
        val expected = listOf(0f, 12f, 25.4f, 83.25f, 114.5f, 126.5f, 146.6f, 199f, 211f)
        boundaries.forEachIndexed { index, minute -> assertEquals("Position at $minute", expected[index], axis.getValue(minute), .0001f) }
    }

    @Test fun duplicateAndNestedLessonsPreserveOccupancyAcrossEmptyTiles() {
        val boundaries = listOf(450, 480, 500, 525, 570, 600)
        val long = ExportTimeline.Span(480, 570, 120f)
        val nested = ExportTimeline.Span(500, 525, 20f)
        val input = ExportTimeline.Input(boundaries, listOf(long, nested))
        val empty = ExportTimeline.Input(emptyList(), emptyList())
        val duplicated = input.copy(spans = listOf(long, nested, nested, long))
        val axes = ExportTimeline.pagePositions(listOf(empty, input, duplicated))
        assertTrue(axes[0].isEmpty())
        assertEquals(axes[1], axes[2])
        assertEquals(12f, axes[1].getValue(480) - axes[1].getValue(450), .0001f)
        assertEquals(12f, axes[1].getValue(600) - axes[1].getValue(570), .0001f)
        for (span in listOf(long, nested)) {
            assertTrue(axes[1].getValue(span.end) - axes[1].getValue(span.start) >= span.minimumHeight)
        }
    }

    @Test fun emptyTeachingPeriodsKeepRoomForAllAxisLabels() {
        val periods = listOf(ExportTimeline.Span(480, 525, 84f), ExportTimeline.Span(535, 580, 84f),
            ExportTimeline.Span(600, 610, 84f))
        val lessons = listOf(ExportTimeline.Span(490, 525, 150f), ExportTimeline.Span(535, 580, 50f))
        val boundaries = (periods + lessons).flatMap { listOf(it.start, it.end) }.distinct().sorted()
        val axis = ExportTimeline.pagePositions(listOf(ExportTimeline.Input(boundaries, lessons, periods))).single()
        periods.forEach { period ->
            assertTrue("Even an unoccupied short period keeps three readable labels",
                axis.getValue(period.end) - axis.getValue(period.start) >= period.minimumHeight - .001f)
        }
        val shortHeight = axis.getValue(525) - axis.getValue(490)
        val longHeight = axis.getValue(580) - axis.getValue(535)
        assertTrue("Duration ordering still applies to courses only", longHeight >= shortHeight + 1f)
        assertEquals("The unoccupied meal break remains compact", 8.4f, axis.getValue(600) - axis.getValue(580), .001f)
    }

    @Test fun protectedPeriodsAloneDoNotAcquireCourseDurationOrdering() {
        val periods = listOf(ExportTimeline.Span(480, 490, 84f), ExportTimeline.Span(600, 645, 84f))
        val boundaries = periods.flatMap { listOf(it.start, it.end) }
        val axis = ExportTimeline.pagePositions(listOf(ExportTimeline.Input(boundaries, emptyList(), periods))).single()
        assertEquals(84f, axis.getValue(490) - axis.getValue(480), .001f)
        assertEquals(84f, axis.getValue(645) - axis.getValue(600), .001f)
        assertEquals(12f, axis.getValue(600) - axis.getValue(490), .001f)
    }

    @Test fun invalidRangesCannotTriggerAFullExport() {
        val first = date(semester.startDate)
        for (last in listOf(first.minusDays(1), first.plusDays(732))) {
            assertThrows(IllegalArgumentException::class.java) {
                ExportUnits.pages(ExportView.DAY, semester, first, last)
            }
        }
        assertThrows(IllegalArgumentException::class.java) { ExportUnits.weekRange(semester, 0, 2) }
    }
}
