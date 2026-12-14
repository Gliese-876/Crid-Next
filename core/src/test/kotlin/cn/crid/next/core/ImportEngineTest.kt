package cn.crid.next.core

import org.junit.Assert.*
import org.junit.Test
import kotlin.test.assertFailsWith

class ImportEngineTest {
    private val semester = Semester("fall", "2026 秋季", "2026-09-07", "2026-10-18", 6, listOf(Period(1, "08:00", "08:45"), Period(2, "09:00", "09:45")))
    private val lesson = Lesson(weeks = listOf(1, 2), weekday = 1, startPeriod = 1, endPeriod = 2, location = "主楼", teacher = "张老师")
    private val course = Course(id = "existing-course", name = "Math", lessons = listOf(lesson),
        color = CourseColors.colorFor("Math"), credits = "2", extra = mapOf("类型" to "必修"))
    private val plan = Plan("original", semester.id, "原方案", listOf(course))
    private val other = Plan("other", semester.id, "其他方案", listOf(course.copy(name = "另一门课")))
    private val state = AppState(listOf(semester), listOf(plan, other), semester.id, plan.id)

    @Test fun `merge preserves metadata and only deduplicates identical normalized meetings`() {
        val pending = Lesson(weeks = listOf(3, 4), weekday = 0, teacher = "待排教师", note = "待定", unscheduled = true)
        val extra = listOf(lesson.copy(teacher = "李老师"), lesson.copy(location = "分楼"),
            lesson.copy(weeks = listOf(3)), lesson.copy(endPeriod = 1), pending, pending.copy(teacher = "王老师"))
        val incoming = course.copy(id = "another", name = "  ＭＡＴＨ ", credits = "3", extra = mapOf("类型" to "选修"),
            lessons = extra + lesson.copy(weeks = listOf(2, 1, 1)) + pending.copy(weeks = listOf(4, 3, 4)))
        val input = ParseResult("导入", listOf(incoming))
        val preview = ImportEngine.preview(input, semester, plan, ImportMode.MERGE)
        assertTrue(preview.errors.toString(), preview.valid)
        assertEquals(2, preview.duplicates)
        assertEquals(0, preview.conflicts)
        assertTrue(preview.warnings.any { "不同授课安排" in it })
        assertTrue(preview.warnings.any { "2 项安排尚未确定上课时间" in it })

        val merged = ImportEngine.apply(state, input, semester.id, plan.id, ImportMode.MERGE, plan.name)
        val saved = merged.plan!!.courses.single()
        assertEquals(course.copy(extra = saved.extra, lessons = listOf(lesson) + extra), saved)
        assertTrue(saved.extra.values.containsAll(listOf("必修", "选修", "3")))
        val restored = PlanCodec.decode(PlanCodec.encode(merged.plan!!))
        assertEquals(listOf(saved), restored.courses)
        assertTrue(restored.warnings.any { "尚未确定上课时间" in it })
    }

    @Test fun `conflicts require an actual intersection in date weeks and clock time`() {
        fun compare(first: Lesson, second: Lesson, expected: Boolean) {
            val input = ParseResult("导入", listOf(course.copy(lessons = listOf(first)),
                course.copy(name = "Physics", lessons = listOf(second))))
            val preview = ImportEngine.preview(input, semester, null, ImportMode.NEW)
            assertTrue(preview.errors.toString(), preview.valid)
            assertEquals(2, preview.courses.size)
            assertEquals(second.toString(), if (expected) 1 else 0, preview.conflicts)
            assertEquals(expected, preview.warnings.any { "时间重叠" in it })
        }

        val odd = lesson.copy(weeks = listOf(5, 1, 3, 3))
        compare(odd, lesson.copy(weeks = listOf(6, 4, 2, 2)), false)
        compare(odd, lesson.copy(weeks = listOf(6, 3, 2)), true)
        val monday = Lesson(date = "2026-09-14", startTime = "08:30", endTime = "09:30")
        compare(lesson, monday, true)
        compare(lesson, monday.copy(date = "2026-09-21"), false)
        compare(lesson, monday.copy(date = "2026-09-15"), false)
        compare(lesson, monday.copy(startTime = "09:45", endTime = "10:00"), false)
    }

    @Test fun `a fixed Sunday checks the teaching week selected for the timetable`() {
        val sunday = lesson.copy(weekday = 7, weeks = listOf(2))
        val weekly = course.copy(lessons = listOf(sunday))
        fun conflicts(date: String, startsSunday: Boolean): Int {
            val fixed = course.copy(name = "Seminar", lessons = listOf(lesson.copy(date = date, weeks = emptyList())))
            return ImportEngine.preview(ParseResult("课表", listOf(weekly, fixed)), semester, null,
                ImportMode.NEW, weekStartsSunday = startsSunday).conflicts
        }
        assertEquals(1, conflicts("2026-09-13", true))
        assertEquals(0, conflicts("2026-09-13", false))
        assertEquals(0, conflicts("2026-09-20", true))
        assertEquals(1, conflicts("2026-09-20", false))
    }

    @Test fun `overlap outside a partial semester week does not count as a conflict`() {
        val partial = semester.copy(startDate = "2026-09-09", endDate = "2026-09-15", weeks = 1)
        fun conflicts(weekday: Int, weeks: List<Int>): Int {
            val sameHour = listOf(lesson.copy(weekday = weekday, weeks = weeks))
            val parsed = ParseResult("课表", listOf(course.copy(lessons = sameHour), course.copy(name = "Physics", lessons = sameHour)))
            val preview = ImportEngine.preview(parsed, partial, null, ImportMode.NEW)
            assertTrue(preview.valid)
            return preview.conflicts
        }
        assertEquals(0, conflicts(1, listOf(1)))
        assertEquals(0, conflicts(3, listOf(2)))
        assertEquals(1, conflicts(3, listOf(1)))
        assertEquals(1, conflicts(1, listOf(1, 2)))
    }

    @Test fun `unrelated weekdays do not exhaust the conflict scan budget`() {
        val classes = List(490) { index ->
            course.copy(name = "Class $index", lessons = listOf(lesson.copy(weekday = index % 7 + 1)))
        }
        val preview = ImportEngine.preview(ParseResult("课表", classes), semester, null, ImportMode.NEW)
        assertTrue(preview.valid)
        assertEquals(7 * (70 * 69 / 2), preview.conflicts)
        assertFalse(preview.warnings.any { it.contains("下限") })
    }

    @Test fun `new and replace only affect the intended plan`() {
        val input = ParseResult("New", listOf(course))
        val created = ImportEngine.apply(state, input, semester.id, plan.id, ImportMode.NEW, input.name)
        assertEquals(state.plans, created.plans.dropLast(1))
        val fresh = created.plan!!
        assertEquals("New", fresh.name)
        assertTrue(fresh.id !in state.plans.map { it.id })

        val incoming = input.copy(courses = listOf(course.copy(name = "Physics")))
        val preview = ImportEngine.preview(incoming, semester, plan, ImportMode.REPLACE)
        assertTrue(preview.warnings.any { "将替换" in it })
        val replaced = ImportEngine.apply(created, incoming, semester.id, plan.id, ImportMode.REPLACE, plan.name)
        assertEquals(plan.id, replaced.selectedPlanId)
        assertEquals("Physics", replaced.plan!!.courses.single().name)
        assertEquals(listOf(other, fresh), replaced.plans.drop(1))
    }

    @Test fun `invalid sources or stale targets never change the selected plan`() {
        val optional = course.copy(lessons = listOf(lesson.copy(location = "", teacher = "")))
        val input = ParseResult("导入", listOf(optional), sourceSemester = "2026-2027学年第一学期")
        val preview = ImportEngine.preview(input, semester, null, ImportMode.NEW)
        assertTrue(preview.errors.toString(), preview.valid)
        for (field in listOf("教师", "地点")) assertTrue(preview.warnings.any { field in it })
        val unnamedTerm = semester.copy(name = "My term")
        assertTrue(ImportEngine.preview(input, unnamedTerm, null, ImportMode.NEW).valid)
        val spring = input.copy(sourceSemester = "2025-2026学年第二学期")
        assertFalse(ImportEngine.preview(spring, unnamedTerm, null, ImportMode.NEW).valid)

        val pending = Lesson(weeks = listOf(1), weekday = 0, unscheduled = true)
        val broken = listOf(
            lesson.copy(endPeriod = 12), lesson.copy(startTime = "08:10", endTime = "09:45"),
            pending.copy(weekday = 1), pending.copy(date = "2026-09-14"),
            pending.copy(startPeriod = 1), pending.copy(endPeriod = 2),
            pending.copy(startTime = "08:00"), pending.copy(endTime = "09:00"),
            pending.copy(weeks = emptyList()), pending.copy(weeks = listOf(0)), pending.copy(weeks = listOf(22)),
            pending.copy(unscheduled = false), lesson.copy(startPeriod = null, endPeriod = null),
        )
        val invalid = broken.map { input.copy(courses = listOf(course, course.copy(name = "Invalid", lessons = listOf(it)))) } +
            listOf(input.copy(errors = listOf("文件损坏")), input.copy(unresolved = listOf("待定")),
                input.copy(sourceSemester = "2025-2026学年第一学期"), input.copy(courses = listOf(course.copy(name = " "))),
                input.copy(courses = listOf(course.copy(lessons = emptyList()))))
        for (bad in invalid) {
            assertFalse(bad.toString(), ImportEngine.preview(bad, semester, plan, ImportMode.MERGE).valid)
            assertFailsWith<IllegalArgumentException> {
                ImportEngine.apply(state, bad, semester.id, plan.id, ImportMode.MERGE, plan.name)
            }
        }
        for (mode in listOf(ImportMode.MERGE, ImportMode.REPLACE)) {
            assertFalse(ImportEngine.preview(input, semester, plan.copy(semesterId = "elsewhere"), mode).valid)
            assertFailsWith<IllegalArgumentException> { ImportEngine.apply(state, input, semester.id, "missing", mode, "") }
            assertFailsWith<IllegalArgumentException> { ImportEngine.apply(state, input, "missing", plan.id, mode, "") }
        }
        assertEquals(listOf(plan, other), state.plans)
    }

    @Test fun `semester validation rejects gaps overlaps inverted times and contradictory duration`() {
        assertTrue(DataValidator.validateSemester(semester).isEmpty())
        assertTrue(DataValidator.validateSemester(semester.copy(weeks = 1)).isNotEmpty())
        assertTrue(DataValidator.validateSemester(semester.copy(periods = listOf(Period(2, "08:00", "08:45")))).isNotEmpty())
        assertTrue(DataValidator.validateSemester(semester.copy(periods = listOf(Period(1, "09:00", "08:45")))).isNotEmpty())
        assertTrue(DataValidator.validateSemester(semester.copy(periods = listOf(Period(1, "08:00", "09:15"), Period(2, "09:00", "09:45")))).isNotEmpty())
    }

    @Test fun `oversized input is rejected before deduplication color assignment or conflict expansion`() {
        val manyCourses = ParseResult("过多", List(DataValidator.MAX_COURSES + 1) { course.copy(name = "课程 $it") })
        val coursePreview = ImportEngine.preview(manyCourses, semester, null, ImportMode.NEW)
        assertFalse(coursePreview.valid)
        assertTrue(coursePreview.courses.isEmpty())
        assertEquals(0, coursePreview.conflicts)
        val manyLessons = ParseResult("过多", listOf(course.copy(lessons = List(DataValidator.MAX_LESSONS + 1) { lesson })))
        val lessonPreview = ImportEngine.preview(manyLessons, semester, null, ImportMode.NEW)
        assertFalse(lessonPreview.valid)
        assertTrue(lessonPreview.courses.isEmpty())
        assertEquals(0, lessonPreview.duplicates)
        assertTrue(DataValidator.validateCourses(listOf(course.copy(name = "字".repeat(301)))).isNotEmpty())
    }

    @Test fun `merge enforces the final plan size without changing existing data`() {
        val existing = plan.copy(courses = listOf(course.copy(lessons = List(1600) { lesson.copy(location = "地点 $it") })))
        val incoming = ParseResult("增加", listOf(course.copy(lessons = List(1600) { lesson.copy(location = "新增地点 $it") })))
        val preview = ImportEngine.preview(incoming, semester, existing, ImportMode.MERGE)
        assertFalse(preview.valid)
        assertTrue(preview.courses.isEmpty())
        assertEquals(1600, existing.courses.single().lessons.size)
    }

    @Test fun `dense valid timetables bound conflict detail and disclose incomplete counting`() {
        val dense = ParseResult("密集", List(500) { course.copy(name = "课程 $it") })
        val preview = ImportEngine.preview(dense, semester, null, ImportMode.NEW)
        assertTrue(preview.valid)
        assertEquals(500, preview.courses.size)
        assertEquals(100_000, preview.conflicts)
        assertEquals(50, preview.warnings.count { it.contains("存在时间重叠") })
        assertTrue(preview.warnings.any { it.contains("至少") && it.contains("下限") })
    }

}
