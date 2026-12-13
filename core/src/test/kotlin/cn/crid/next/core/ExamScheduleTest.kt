package cn.crid.next.core

import cn.crid.next.core.importer.TimetableParser
import java.time.LocalDate
import org.junit.Assert.*
import org.junit.Test

class ExamScheduleTest {
    private val date = LocalDate.of(2026, 12, 21)
    private val semester = Semester("term", "2026 秋季", "2026-12-14", "2026-12-27", 2,
        listOf(Period(1, "08:30", "09:15"), Period(2, "09:30", "10:15")))
    private val regular = Course("class", "数学", lessons = listOf(
        Lesson(weeks = listOf(2), weekday = 1, startPeriod = 1, endPeriod = 2, location = "A101")))
    private val exam = Course("exam", "数学", extra = mapOf("课程代码" to "M01"), isExam = true,
        lessons = listOf(Lesson(date = date.toString(), weekday = 1, startTime = "08:30", endTime = "10:15",
            location = "B202", note = "座位号：03")))
    private val plan = Plan("plan", semester.id, "期末", listOf(regular, exam))
    private val state = AppState(listOf(semester), listOf(plan), semester.id, plan.id)

    @Test fun campusExamRowsAndCopiedTextRetainBlankCellsAndTheExamSitting() {
        val header = listOf("序号", "考试轮次名称", "课程", "学分", "类别", "考核方式", "考试时间", "考试地点", "座位号")
        val row = listOf("1", "2026-2027学年秋季学期期末考试（17-18周）轮次", "[ABC12345]测试课程Ⅲ", "3.0",
            "专业类别", "考试", "2027-01-04(18周 星期一)10:00-11:40", "", "12")
        val rows = listOf(header, row)
        val text = rows.joinToString("\r\n") { it.joinToString("\t") }
        val parsed = listOf(TimetableParser.parseExamRows(rows), TimetableParser.parseExamText(text),
            TimetableParser.parse("\uFEFF$text".toByteArray(), "考试安排.tsv"))
        for (result in parsed) {
            assertTrue(result.errors.toString(), result.valid)
            val course = result.courses.single()
            assertTrue(course.isExam)
            assertEquals("测试课程Ⅲ", course.name)
            assertEquals("ABC12345", course.extra["课程代码"])
            assertEquals(Lesson(date = "2027-01-04", weekday = 1, startTime = "10:00", endTime = "11:40",
                location = "", note = "座位号：12"), course.lessons.single())
        }
        assertFalse(TimetableParser.parseExamText("课程名称\t上课时间地点\n数学\t1周 一[1-2] A101").valid)
        assertFalse(TimetableParser.parseExamRows(listOf(header, List(129) { "" })).valid)
    }

    @Test fun unresolvedRowsNeedExplicitSelectionAndCannotHideAnOutOfTermExam() {
        val header = listOf("课程", "考试时间", "考试地点", "座位号")
        val confirmed = listOf("数学", "2026-12-21 08:30-10:15", "B202", "03")
        val pending = listOf("物理", "待定", "", "")
        val outside = listOf("化学", "2027-01-04 08:30-10:15", "A103", "")
        fun preview(input: ParseResult) = ImportEngine.preview(input, semester, plan, ImportMode.MERGE)
        val allPending = TimetableParser.parseExamRows(listOf(header, pending))
        assertFalse(allPending.valid)
        assertTrue(allPending.courses.isEmpty())
        assertFalse(preview(allPending.copy(unresolved = emptyList())).valid)
        val mixed = TimetableParser.parseExamRows(listOf(header, confirmed, pending))
        assertEquals(1, mixed.unresolved.size)
        assertEquals(1, mixed.courses.size)
        assertFalse(preview(mixed).valid)
        assertTrue(preview(mixed.copy(unresolved = emptyList())).valid)
        val late = TimetableParser.parseExamRows(listOf(header, confirmed, pending, outside))
        val latePreview = preview(late.copy(unresolved = emptyList()))
        assertFalse(latePreview.valid)
        assertTrue(latePreview.errors.any { "超出目标学期" in it })
    }

    @Test fun mixedWorkbookImportsAsTwoSeparateEntriesAndReportsTheTimeConflict() {
        val html = """
            <table><tr><th>课程名称</th><th>上课时间地点</th></tr>
              <tr><td>数学</td><td>2周 一[1-2] A101</td></tr></table>
            <table><tr><th>课程名称</th><th>考试时间</th><th>考试地点</th><th>座位号</th></tr>
              <tr><td>数学</td><td>2026-12-21 08:30-10:15</td><td>B202</td><td>03</td></tr></table>
        """.trimIndent()
        val input = TimetableParser.parse(html.toByteArray(), "期末.xls")
        assertTrue(input.errors.toString(), input.valid)
        val preview = ImportEngine.preview(input, semester, null, ImportMode.NEW)
        assertEquals(1, preview.conflicts)
        assertEquals(2, preview.courses.size)
        assertEquals(exam.lessons, preview.courses.single { it.isExam }.lessons)
        assertEquals(regular.lessons, preview.courses.single { !it.isExam }.lessons)
        val invalid = TimetableParser.parse(html.replace("08:30-10:15", "待定").toByteArray(), "期末.xls")
        assertFalse(invalid.valid)
        assertTrue(invalid.errors.any { "考试" in it })
    }

    @Test fun examImportsKeepTheOriginalClassAndDeduplicateOnlyIdenticalExamArrangements() {
        val original = state.copy(plans = listOf(plan.copy(courses = listOf(regular))))
        fun merge(target: AppState, incoming: Course): AppState = ImportEngine.apply(target,
            ParseResult("考试", listOf(incoming)), semester.id, plan.id, ImportMode.MERGE, plan.name)
        val imported = merge(original, exam)
        val courses = imported.plan!!.courses
        assertEquals(2, courses.size)
        assertEquals(regular.id, courses.single { !it.isExam }.id)
        val examId = courses.single { it.isExam }.id
        assertNotEquals(regular.id, examId)
        assertEquals(imported, merge(imported, exam.copy(name = " 数学 ")))
        val second = exam.lessons.single().copy(startTime = "13:00", endTime = "15:00", note = "座位号：12")
        val updated = merge(imported, exam.copy(lessons = listOf(second))).plan!!.courses.single { it.isExam }
        assertEquals(examId, updated.id)
        assertEquals(exam.lessons + second, updated.lessons)
    }

    @Test fun sameNameAndIdenticalClockTimesCannotCombineExamAndClassCards() {
        val regularAndExam = ScheduleEngine.prepare(semester, plan, Settings(), HolidayCalendar()).occurrences(date)
        val cards = displayCourses(regularAndExam)
        assertEquals(2, cards.size)
        assertTrue(cards.first().representative.course.isExam)
        assertEquals(setOf(false, true), cards.map { it.representative.course.isExam }.toSet())
        val differentWeek = regularAndExam.single { !it.course.isExam }.copy(statuses = setOf(OccurrenceStatus.OUT_OF_WEEK), week = 1,
            lesson = regular.lessons.single().copy(weeks = listOf(1)))
        assertEquals(2, displayCourses(listOf(differentWeek, regularAndExam.single { it.course.isExam })).size)
    }

    @Test fun holidaysAndMakeupDatesDoNotCancelOrRepeatExplicitExams() {
        val holiday = HolidayDay(date.toString(), "假日", statutory = true)
        val makeup = HolidayDay("2026-12-26", "调课", workday = true, teachingDate = date.toString())
        val settings = Settings(makeupMode = MakeupMode.ON)
        val calendar = HolidayCalendar(days = listOf(holiday, makeup))
        val schedule = ScheduleEngine.prepare(semester, plan, settings, calendar)
        val day = schedule.occurrences(date)
        assertTrue(schedule.isHoliday(date))
        assertFalse(day.single { !it.course.isExam }.isActual)
        val fixed = day.single { it.course.isExam }
        assertTrue(fixed.isActual)
        assertNull(fixed.holidayName)
        assertEquals(day, ScheduleEngine.occurrences(semester, plan, date, settings, calendar))
        assertFalse(schedule.occurrences(date.plusDays(5)).single().course.isExam)
        val moved = exam.copy(lessons = listOf(exam.lessons.single().copy(date = makeup.date, weekday = 6)))
        val onMakeup = ScheduleEngine.occurrences(semester, plan.copy(courses = listOf(moved)),
            date.plusDays(5), settings, calendar).single()
        assertTrue(onMakeup.isActual)
        assertTrue(onMakeup.statuses.isEmpty())
    }

    @Test fun editsAndDeletesStayInsideTheChosenType() {
        val target = CourseEditing.editTarget(state, plan.id, exam.id)
        assertEquals(listOf(exam), target.expectedCourses)
        assertEquals(listOf(regular), CourseEditing.editTarget(state, plan.id, regular.id).expectedCourses)
        val changed = CourseEditing.save(state, target, exam.copy(isExam = false, credits = "2"))
        assertEquals(exam.copy(credits = "2"), changed.plan!!.courses.single { it.isExam })
        assertEquals(listOf(regular), CourseEditing.delete(state, target).plan!!.courses)
        assertEquals(listOf(exam), CourseEditing.deleteLesson(state,
            CourseEditing.editTarget(state, plan.id, regular.id), regular.id, 0).plan!!.courses)
    }

    @Test fun planExchangeRetainsExamsAndLeavesOrdinaryVersionOneCoursesUnchanged() {
        val ordinary = PlanCodec.encode(plan.copy(courses = listOf(regular)))
        assertFalse("isExam" in ordinary)
        assertFalse(PlanCodec.decode(ordinary).courses.single().isExam)
        val encoded = PlanCodec.encode(plan)
        assertTrue("\"isExam\": true" in encoded)
        val restored = PlanCodec.decode(encoded)
        assertTrue(restored.errors.toString(), restored.valid)
        assertEquals(plan.courses, restored.courses)
        val malformed = ordinary.replaceFirst("\"lessons\"", "\"isExam\": true, \"lessons\"")
        assertFalse(PlanCodec.decode(malformed).valid)
    }

    @Test fun invalidExamTimingCannotReplaceAnExistingPlan() {
        val lesson = exam.lessons.single()
        for (invalid in listOf(lesson.copy(weeks = listOf(1)), lesson.copy(date = null), lesson.copy(startTime = null),
            lesson.copy(endTime = "08:20"), lesson.copy(startPeriod = 1, endPeriod = 2),
            lesson.copy(date = "2027-01-01"))) {
            val input = ParseResult("考试", listOf(exam.copy(lessons = listOf(invalid))))
            assertFalse(ImportEngine.preview(input, semester, plan, ImportMode.REPLACE).valid)
            assertThrows(IllegalArgumentException::class.java) {
                ImportEngine.apply(state, input, semester.id, plan.id, ImportMode.REPLACE, plan.name)
            }
        }
        assertEquals(plan, state.plan)
    }
}
