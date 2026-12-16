package cn.crid.next.ui

import cn.crid.next.core.Course
import cn.crid.next.core.Plan
import cn.crid.next.core.ScheduleEngine
import cn.crid.next.core.Semester
import cn.crid.next.core.Settings
import cn.crid.next.core.HolidayCalendar
import cn.crid.next.core.Lesson
import cn.crid.next.core.Occurrence
import cn.crid.next.core.OccurrenceStatus
import cn.crid.next.core.Period
import cn.crid.next.core.TimetableBreakDisplay
import java.time.LocalDate
import java.time.LocalTime
import kotlin.math.roundToInt
import org.junit.Assert.*
import org.junit.Test

class TimetableLayoutTest {
    private val periods = listOf(
        Period(1, "08:00", "08:45"), Period(2, "08:55", "09:40"),
        Period(3, "10:00", "10:45"), Period(4, "10:55", "11:40"),
        Period(5, "14:00", "14:45"), Period(6, "14:55", "15:40"),
        Period(7, "16:00", "16:45"), Period(8, "16:55", "17:40"),
        Period(9, "19:00", "19:45"), Period(10, "19:55", "20:40"),
        Period(11, "20:50", "21:35"), Period(12, "21:45", "22:30"),
    )

    @Test fun semesterRingCountsCompletedDatesIncludingTheLastDayOnlyAfterMidnight() {
        val term = Semester("term", "Spring", "2028-02-28", "2028-03-01", 1, periods)
        val first = LocalDate.parse(term.startDate)
        for (offset in -1L..4L) {
            val progress = SemesterProgress(term, first.plusDays(offset))
            assertEquals(3L, progress.total)
            assertEquals(offset.coerceIn(0L, 3L), progress.elapsed)
            assertEquals(progress.elapsed / 3f, progress.fraction, .0001f)
        }
        val single = term.copy(endDate = term.startDate)
        assertEquals(0L, SemesterProgress(single, first).percent)
        assertEquals(100L, SemesterProgress(single, first.plusDays(1)).percent)
    }

    @Test fun simultaneousCoursesReuseHorizontalLanesOrOpenOneChooser() {
        val events = listOf(occurrence("A", "08:00", "09:00"), occurrence("B", "08:15", "10:00"),
            occurrence("C", "09:00", "09:30"))
        val narrow = timetableGroups(events, 1).single()
        assertEquals(3, narrow.conflictCourseCount)
        val wide = timetableGroups(events, 2)
        assertEquals(listOf(0, 1, 0), wide.map { it.lane })
        assertTrue(wide.all { it.lanes == 2 && it.courses.size == 1 })
        assertEquals(events.map { it.start }, wide.map { it.start })
        assertEquals(events.map { it.end }, wide.map { it.end })
        val crowded = events + occurrence("D", "08:45", "09:15")
        assertEquals(4, timetableGroups(crowded, 2).single().courses.size)
    }

    @Test fun preparedWeeksRemainDateSpecificAndEvictDistantWeeks() {
        val semester = Semester("term", "Test", "2026-09-07", "2026-11-29", 12, periods)
        val first = LocalDate.parse(semester.startDate)
        val source = Lesson(weeks = listOf(1), weekday = 1, startPeriod = 1, endPeriod = 2)
        val plan = Plan(semesterId = semester.id, name = "Fall", courses = listOf(Course(name = "Math", lessons = listOf(source))))
        val schedule = ScheduleEngine.prepare(semester, plan,
            Settings(holidaysEnabled = false, showOutOfWeek = true), HolidayCalendar())
        val cache = WeekLayoutCache(schedule, WeekAxisCache(periods, TimetableBreakDisplay.NONE, 1f, 2f))
        val firstWeek = cache.resolve(first)
        val nextWeek = cache.resolve(first.plusWeeks(1))
        assertTrue(firstWeek.layouts[0].single().representative.isActual)
        assertFalse(nextWeek.layouts[0].single().representative.isActual)
        assertSame(firstWeek, cache.resolve(first))
        assertSame(nextWeek, cache.resolve(first.plusWeeks(1)))
        for (n in 2L..6L) cache.resolve(first.plusWeeks(n))
        assertNotSame(firstWeek, cache.resolve(first))
    }

    @Test fun progressStartsAtZeroAndStopsAtTheScheduledEnd() {
        val from = LocalTime.of(8, 0)
        val to = LocalTime.of(9, 0)
        assertEquals(0f, courseFraction(from, to, from.minusMinutes(1)), 0f)
        assertEquals(0f, courseFraction(from, to, from), 0f)
        assertEquals(.5f, courseFraction(from, to, from.plusMinutes(30)), 0f)
        assertEquals(1f, courseFraction(from, to, to.plusMinutes(15)), 0f)
    }

    @Test fun weekAxisReuseDependsOnOccupiedTimesAndLayoutPreferences() {
        val first = MinuteSpan(480, 580)
        val second = MinuteSpan(840, 885)
        val cache = WeekAxisCache(periods, TimetableBreakDisplay.NONE, 1f, 2f)
        val axis = cache.resolve(setOf(first, second))
        assertSame(axis, cache.resolve(setOf(second, first)))
        assertEquals(axis.y(480) to axis.y(525), axis.periodPositions.first())
        val changed = cache.resolve(setOf(first, second, MinuteSpan(450, 472)))
        assertNotSame(axis, changed)
        assertEquals(450, changed.startMinute)
        val enlarged = WeekAxisCache(periods, TimetableBreakDisplay.BOTH, 2f, 3f)
        assertEquals(2, enlarged.breaks.size)
        assertTrue(enlarged.resolve(setOf(first, second)).height > axis.height)
    }

    @Test fun largeFontWeekdayLabelsKeepAllSevenDaysAndFullSpokenDates() {
        val monday = java.time.LocalDate.of(2026, 12, 14)
        val days = (0..6).map { monday.plusDays(it.toLong()) }
        for (language in listOf(cn.crid.next.core.Language.ZH_CN, cn.crid.next.core.Language.ZH_TW)) {
            val text = UiText(language)
            assertEquals("一二三四五六日", days.joinToString("") { text.weekdayInColumn(it, 1.5f) })
            assertTrue(days.all { text.date(it).length > text.weekdayInColumn(it, 1.5f).length })
            assertTrue(days.all { text.weekdayInColumn(it, 3f) == text.weekday(it) })
        }
        val english = UiText(cn.crid.next.core.Language.EN)
        assertEquals(listOf("Mo", "Tu", "We", "Th", "Fr", "Sa", "Su"), days.map { english.weekdayInColumn(it, 2f) })
        assertEquals("W", english.weekdayInColumn(days[2], 1.2f))
    }

    @Test fun allSevenColumnsStayInsideNormalViewportAtEveryFontScale() {
        listOf(300f, 360f, 600f, 900f).forEach { viewport ->
            listOf(1f, 1.5f, 2f).forEach { fontScale ->
                val available = viewport - 28f
                val layout = timetableColumns(available, 7, fontScale)
                assertFalse("Unexpected scroll at $viewport dp", layout.scrolls)
                assertTrue(layout.dayWidth > 0f)
                assertEquals(available, layout.dayLeft(6) + layout.dayWidth, .001f)
            }
        }
        assertTrue(timetableColumns(271f, 7).scrolls)
    }

    @Test fun increasingDurationPreservesReadableCardHeightsAcrossTheWholeDay() {
        val spans = (1..1439).map { MinuteSpan(0, it) }
        val axis = TimetableAxis(periods, spans)
        for ((shorter, longer) in spans.zipWithNext()) {
            assertTrue("Height must increase at $longer", axis.lessonHeight(longer) > axis.lessonHeight(shorter))
        }
        assertTrue(axis.requiredLessonHeight(MinuteSpan(0, 45)) >= 74f)
        assertEquals(160f, axis.requiredLessonHeight(MinuteSpan(0, 100)), .001f)
        assertTrue(axis.requiredLessonHeight(MinuteSpan(0, 165)) < 265f)
    }

    @Test fun evenNestedAndVerySmallCardsKeepAVisiblePixelStep() {
        var minute = 60
        val ordinary = listOf(1, 5, 30, 45, 46, 90, 91, 165).map { duration ->
            MinuteSpan(minute, minute + duration).also { minute += duration + 10 }
        }
        val shortAndLong = listOf(MinuteSpan(480, 525), MinuteSpan(600, 646))
        val nested = (0..5).map { MinuteSpan(480 + it * 8, 481 + it * 8) } + shortAndLong
        for (density in listOf(1f, 2f, 3f)) {
            val step = 1f / density + .001f
            val fallback = TimetableAxis(periods, nested, .01f, minimumHeightStep = step)
            val tiny = TimetableAxis(emptyList(), shortAndLong, .0001f, minimumLessonHeight = 0f,
                heightSmoothing = .0001f, minimumHeightStep = step)
            assertTrue(fallback.usesUniformFallback)
            assertTrue("Nested cards must not create an unbounded axis", fallback.height < 10_000f)
            assertPixelHeightsStrictlyIncrease(fallback, nested, density)
            assertPixelHeightsStrictlyIncrease(tiny, shortAndLong, density)
            assertPixelHeightsStrictlyIncrease(TimetableAxis(emptyList(), ordinary, .01f,
                minimumHeightStep = step), ordinary, density)
        }
    }

    @Test fun theSharedAxisFitsStaggeredClassesCustomHoursAndClassesCrossingLunch() {
        val scenarios = listOf(
            listOf(MinuteSpan(480, 525), MinuteSpan(500, 520), MinuteSpan(600, 645), MinuteSpan(840, 930)),
            listOf(MinuteSpan(480, 525), MinuteSpan(500, 590), MinuteSpan(520, 685), MinuteSpan(590, 635)),
            listOf(MinuteSpan(480, 525), MinuteSpan(525, 615), MinuteSpan(620, 785), MinuteSpan(840, 885)),
            listOf(MinuteSpan(450, 480), MinuteSpan(660, 900), MinuteSpan(1350, 1380)),
            listOf(MinuteSpan(480, 525), MinuteSpan(535, 580), MinuteSpan(480, 580), MinuteSpan(840, 940)),
        )
        for (spans in scenarios) {
            val axis = TimetableAxis(periods, spans)
            val enlarged = TimetableAxis(periods, spans, 3.2f, gapHeight = 12f,
                minimumLessonHeight = 128f, heightSmoothing = 16f)
            for (span in spans) {
                assertTrue(span.start >= axis.startMinute && span.end <= axis.endMinute)
                assertCardFits(axis, span)
                assertCardFits(enlarged, span)
                assertEquals(axis.requiredLessonHeight(span) * 2, enlarged.requiredLessonHeight(span), .001f)
                assertTrue(enlarged.lessonHeight(span) > axis.lessonHeight(span))
            }
            for (minute in axis.startMinute until axis.endMinute) {
                assertTrue("Axis reversed at $minute for $spans", axis.y(minute + 1) > axis.y(minute))
            }
            assertPixelHeightsStrictlyIncrease(axis, spans, 1f)
        }
    }

    @Test fun lunchGapsCompressButAllTwelvePeriodLabelsKeepTheirPositions() {
        val axis = TimetableAxis(periods, emptyList())
        assertEquals(480, axis.startMinute)
        assertEquals(1350, axis.endMinute)
        assertEquals(6f, axis.y(840) - axis.y(700), .001f)
        periods.forEach { period ->
            val start = LocalTime.parse(period.start).minuteOfDay()
            val end = LocalTime.parse(period.end).minuteOfDay()
            assertEquals(72f, axis.y(end) - axis.y(start), .001f)
        }
    }

    @Test fun breakChoicesUseTheSemesterTimes() {
        val lunch = TimetableBreak(TimetableBreakKind.LUNCH, MinuteSpan(700, 840))
        val evening = TimetableBreak(TimetableBreakKind.EVENING, MinuteSpan(1060, 1140))
        assertEquals(emptyList<TimetableBreak>(), timetableBreaks(periods, TimetableBreakDisplay.NONE))
        assertEquals(listOf(lunch), timetableBreaks(periods, TimetableBreakDisplay.LUNCH))
        assertEquals(listOf(evening), timetableBreaks(periods, TimetableBreakDisplay.EVENING))
        assertEquals(listOf(lunch, evening), timetableBreaks(periods, TimetableBreakDisplay.BOTH))
    }

    @Test fun aLaterLunchIsDetectedWithoutLabelingAShortEveningBreak() {
        val custom = listOf(
            Period(1, "11:00", "12:10"), Period(2, "13:20", "14:05"),
            Period(3, "17:10", "17:55"), Period(4, "18:10", "18:55"),
        )
        assertEquals(listOf(TimetableBreak(TimetableBreakKind.LUNCH, MinuteSpan(730, 800))),
            timetableBreaks(custom, TimetableBreakDisplay.BOTH))
    }

    @Test fun aVisibleBreakHasRoomForLabelsEvenWhenALessonSplitsIt() {
        val lunch = timetableBreaks(periods, TimetableBreakDisplay.LUNCH).single().span
        val lesson = MinuteSpan(737, 742)
        val axis = TimetableAxis(periods, listOf(lesson), displayedBreaks = listOf(lunch), minimumBreakHeight = 46f)
        assertTrue(axis.y(lunch.end) - axis.y(lunch.start) >= 46f)
        assertEquals(6f, axis.y(1140) - axis.y(1060), .001f)
        assertCardFits(axis, lesson)
    }

    @Test fun everyMinuteInterpolatesWithinItsOwnAxisSegmentIncludingCompressedGaps() {
        val spans = listOf(MinuteSpan(471, 536), MinuteSpan(623, 699), MinuteSpan(825, 934))
        val axis = TimetableAxis(periods, spans)
        val boundaries = (periods.flatMap {
            listOf(LocalTime.parse(it.start).minuteOfDay(), LocalTime.parse(it.end).minuteOfDay())
        } + spans.flatMap { listOf(it.start, it.end) }).distinct().sorted()
        boundaries.zipWithNext().forEach { (start, end) ->
            val from = axis.y(start)
            val to = axis.y(end)
            for (minute in start..end) {
                val expected = from + (to - from) * (minute - start) / (end - start)
                assertEquals("Minute $minute must stay on its own segment", expected, axis.y(minute), .001f)
            }
        }
        assertEquals(0f, axis.y(boundaries.first() - 1), 0f)
        assertEquals(axis.height, axis.y(boundaries.last() + 1), 0f)
        assertEquals(0f, TimetableAxis(emptyList(), emptyList()).y(600), 0f)
    }

    @Test fun aCancelledOrOffWeekBridgeDoesNotCreateAConflict() {
        val early = occurrence("A", "08:00", "09:00")
        val late = occurrence("C", "09:30", "10:30")
        val bridge = occurrence("B", "08:30", "10:00")
        for (inactive in listOf(OccurrenceStatus.OUT_OF_WEEK, OccurrenceStatus.HOLIDAY)) {
            val other = bridge.copy(statuses = setOf(inactive))
            val separate = timetableGroups(listOf(early, other, late)).single()
            assertEquals(3, separate.courses.size)
            assertFalse(separate.hasConflict)
            val concurrent = timetableGroups(listOf(early, other, occurrence("C", "08:00", "10:30"))).single()
            assertEquals(2, concurrent.conflictCourseCount)
        }
    }

    @Test fun combinedPeriodsKeepTheirBreakAndDoNotCountTheSameCardTwice() {
        fun period(n: Int, start: String, end: String) = occurrence("Math", start, end).copy(
            lesson = Lesson(weeks = listOf(1), weekday = 1, startPeriod = n, endPeriod = n))
        val morning = listOf(period(2, "09:00", "09:45"), period(1, "08:00", "08:45"))
        val gap = occurrence("Break", "08:45", "09:00")
        assertFalse(timetableGroups(morning + gap).single().hasConflict)
        val inside = listOf(occurrence("A", "08:20", "08:25"), occurrence("B", "09:15", "09:30"))
        assertEquals(3, timetableGroups(morning + gap + inside).single().conflictCourseCount)
    }

    @Test fun touchingTimesAndDifferentDaysDoNotConflict() {
        val first = occurrence("A", "09:00", "10:00")
        val next = occurrence("B", "10:00", "11:00")
        val anotherDay = first.copy(date = first.date.plusWeeks(1), week = 2)
        val groups = timetableGroups(listOf(first, next, anotherDay))
        assertEquals(3, groups.size)
        assertTrue(groups.none { it.hasConflict })
    }

    @Test fun actualDatedAndRecurringLessonsOnTheSameDisplayedDateCanConflict() {
        val recurring = occurrence("A", "09:00", "10:00", statuses = setOf(OccurrenceStatus.MAKEUP))
        val ordinary = occurrence("B", "09:00", "10:00")
        val dated = ordinary.copy(lesson = ordinary.lesson.copy(date = ordinary.date.toString(), weeks = emptyList()), week = 2)
        // A make-up source week can differ from the date's display week; both still occur today.
        val group = timetableGroups(listOf(recurring, dated)).single()
        assertTrue(group.hasConflict)
        assertEquals(2, group.conflictCourseCount)
    }

    @Test fun aLongOtherWeekRecordCannotBridgeTwoSeparateCurrentArrangementsOfTheSameCourse() {
        val morning = occurrence("Math", "09:00", "09:45")
        val later = occurrence("Math", "10:00", "10:45")
        val other = occurrence("Math", "08:45", "11:00", weeks = listOf(2), statuses = setOf(OccurrenceStatus.OUT_OF_WEEK))
        val groups = timetableGroups(listOf(other, later, morning))
        assertEquals(2, groups.size)
        assertEquals(listOf(morning.start, later.start), groups.map { it.start })
        assertEquals(listOf(morning.end, later.end), groups.map { it.end })
        assertEquals(setOf(morning, later, other), groups.flatMap { it.occurrences }.toSet())
        assertTrue(groups.none { it.hasConflict })
    }

    @Test fun todayKeepsAVisibleMinuteStepWhenLongTextRequiresExtraSpace() {
        val spans = listOf(MinuteSpan(480, 510), MinuteSpan(481, 511), MinuteSpan(720, 751), MinuteSpan(1140, 1260))
        val heights = todayAgendaHeights(spans, listOf(190, 84, 84, 84), 1f, 1f)
        assertEquals(heights[0], heights[1])
        assertTrue(heights[0] >= 190 && heights[2] > heights[0] && heights[3] > heights[2])
        assertTrue("A short course should not stretch a two-hour class indefinitely", heights[3] < 300)
        for (density in listOf(1f, 2f, 3f)) {
            val durations = listOf(30, 45, 60, 99, 100, 101, 180)
            val meetings = durations.map { MinuteSpan(480, 480 + it) }
            val pixels = todayAgendaHeights(meetings, List(meetings.size) { 0 }, density, 1f)
            assertTrue(pixels.zipWithNext().all { (shorter, longer) -> longer > shorter })
            assertEquals((84f * density).roundToInt(), pixels[4])
            assertEquals(((84f + 12f * kotlin.math.ln1p(67.2f / 12f)) * density).roundToInt(), pixels.last())
        }
    }

    @Test fun theReferenceUsesTheSemestersActualPeriodPairsAndIgnoresLunch() {
        val custom = listOf(Period(1, "08:00", "08:40"), Period(2, "08:45", "09:25"),
            Period(3, "13:00", "13:40"), Period(4, "13:45", "14:25"))
        assertEquals(85, todayReferenceDuration(custom.reversed()))
        val spans = listOf(MinuteSpan(480, 520), MinuteSpan(780, 865), MinuteSpan(1080, 1210))
        assertEquals(84, todayAgendaHeights(spans, listOf(76, 84, 84), 1f, 1f, todayReferenceDuration(custom))[1])
        assertEquals(80, todayReferenceDuration(custom.take(1)))
        assertEquals(100, todayReferenceDuration(emptyList()))
    }

    @Test fun roomTakesPriorityOverTeacherWhenTheWeeklyTileIsNarrow() {
        fun lines(rooms: Int, available: Float) = courseTileLines(2, rooms, 2, 14f, 13f, available)
        assertEquals(CourseTileLines(2, 1, 0), lines(2, 54f))
        assertEquals(CourseTileLines(2, 2, 0), lines(2, 70f))
        assertEquals(CourseTileLines(2, 2, 1), lines(2, 73f))
        assertEquals(CourseTileLines(2, 0, 1), lines(0, 54f))
    }

    private fun assertPixelHeightsStrictlyIncrease(axis: TimetableAxis, spans: List<MinuteSpan>, density: Float) {
        spans.forEach { shorter ->
            spans.filter { it.end - it.start > shorter.end - shorter.start }.forEach { longer ->
                val shortPixels = (axis.lessonHeight(shorter) * density).roundToInt()
                val longPixels = (axis.lessonHeight(longer) * density).roundToInt()
                assertTrue("$longer must be visibly taller than $shorter at density $density ($longPixels vs $shortPixels)", longPixels > shortPixels)
            }
        }
    }

    private fun assertCardFits(axis: TimetableAxis, span: MinuteSpan) {
        assertEquals("Card $span must end at its real end tick", axis.y(span.end), axis.y(span.start) + axis.lessonHeight(span), .001f)
        assertTrue("Card $span must satisfy its readable minimum", axis.lessonHeight(span) >= axis.requiredLessonHeight(span) - .001f)
    }

    private fun occurrence(name: String, start: String, end: String, weeks: List<Int> = listOf(1),
                           statuses: Set<OccurrenceStatus> = emptySet()): Occurrence {
        val lesson = Lesson(weeks = weeks, startTime = start, endTime = end)
        return Occurrence(Course(name = name, lessons = listOf(lesson)), lesson, LocalDate.of(2026, 9, 7),
            LocalTime.parse(start), LocalTime.parse(end), 1, statuses)
    }
}
