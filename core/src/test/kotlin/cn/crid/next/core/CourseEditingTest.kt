package cn.crid.next.core

import kotlinx.serialization.decodeFromString
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import org.junit.Assert.*
import org.junit.Test
import kotlin.test.assertFailsWith

class CourseEditingTest {
    private val semester = Semester(
        id = "semester", name = "Autumn", startDate = "2026-09-07", endDate = "2026-09-27", weeks = 3,
        periods = listOf(
            Period(1, "08:00", "08:45"), Period(2, "08:55", "09:40"),
            Period(3, "10:00", "10:45"), Period(4, "10:55", "11:40"),
        ),
    )
    private val recurring = Lesson(
        weeks = listOf(1, 2, 3), weekday = 1, startPeriod = 1, endPeriod = 2,
        location = "Room A", teacher = "Teacher A", note = "Lecture",
    )
    private val primary = Course(
        id = "math-a", name = "Math", color = 0xff2864a0.toInt(), credits = "2",
        extra = mapOf("Department" to "Science", "Source" to "First record"), lessons = listOf(recurring),
    )
    private val secondary = primary.copy(
        id = "math-b", name = "  ＭＡＴＨ  ", color = 0xffc78932.toInt(), credits = "3",
        extra = mapOf("Department" to "Engineering", "Source" to "Second record", "Code" to "M102"),
        lessons = listOf(recurring.copy(weeks = listOf(2), teacher = "Teacher B", location = "Room B", note = "Lab")),
    )
    private val unrelated = primary.copy(id = "history", name = "History", color = 0xff2f8a84.toInt())
    private val plan = Plan(id = "plan", semesterId = semester.id, name = "My plan", courses = listOf(primary, unrelated, secondary))
    private val otherPlan = Plan(id = "other-plan", semesterId = semester.id, name = "Other plan", courses = listOf(primary.copy(id = "other-math")))
    private val initial = AppState(
        semesters = listOf(semester), plans = listOf(plan, otherPlan), selectedSemesterId = semester.id, selectedPlanId = plan.id,
    )

    private val captured = CourseEditing.editTarget(initial, plan.id, secondary.id)
    private val create = CourseEditing.newTarget(initial, plan.id)

    private fun AppState.withCourses(vararg courses: Course) = copy(
        plans = plans.map { if (it.id == captured.planId) it.copy(courses = courses.toList()) else it },
    )

    @Test fun `a restored edit replaces captured sources in place and preserves concurrent work`() {
        val third = secondary.copy(id = "math-c", credits = "4", extra = mapOf("Department" to "Arts"),
            lessons = listOf(recurring, recurring))
        val state = initial.withCourses(primary, unrelated, secondary, third)
        val opened = CourseEditing.editTarget(state, plan.id, secondary.id)
        val target = Json.decodeFromString<CourseEditTarget>(Json.encodeToString(opened))
        assertEquals(CourseEditTarget(plan.id, semester.id, listOf(primary, secondary, third)), target)
        val combined = requireNotNull(CourseEditing.combinedCourse(target))
        assertEquals(primary.id, combined.id)
        assertEquals(primary.color, combined.color)
        assertEquals(primary.credits, combined.credits)
        assertEquals(primary.lessons + secondary.lessons + third.lessons, combined.lessons)
        assertEquals("Science", combined.extra["Department"])
        assertEquals("First record", combined.extra["Source"])
        assertEquals("M102", combined.extra["Code"])
        assertTrue(combined.extra.values.containsAll(listOf("Engineering", "Arts", "Second record", "3", "4")))

        val added = unrelated.copy(id = "new", name = "Cinema", color = 0)
        val changed = unrelated.copy(credits = "5")
        val current = state.copy(selectedPlanId = otherPlan.id, settings = Settings(remindersEnabled = true),
            plans = listOf(plan.copy(name = "Updated"), otherPlan.copy(courses = emptyList())))
            .withCourses(added, primary, changed, secondary, third)
        val before = Json.encodeToString(current)
        val renamed = combined.copy(name = "Advanced Math")
        val saved = CourseEditing.save(current, target, renamed.copy(id = "replacement"))
        assertEquals(current.withCourses(added, renamed, changed), saved)
        assertEquals(before, Json.encodeToString(current))
    }

    @Test fun `a stale target rejects save delete and lesson deletion atomically`() {
        val moved = semester.copy(id = "other")
        val missing = listOf(
            initial.copy(plans = listOf(otherPlan)),
            initial.copy(semesters = emptyList()),
            initial.copy(semesters = listOf(semester, moved), plans = listOf(plan.copy(semesterId = moved.id))),
        )
        val updated = listOf(
            initial.withCourses(primary.copy(name = "Changed"), secondary),
            initial.withCourses(primary.copy(color = 123), secondary),
            initial.withCourses(primary.copy(extra = emptyMap()), secondary),
            initial.withCourses(primary, secondary.copy(lessons = listOf(recurring))),
            initial.withCourses(secondary), initial.withCourses(primary),
        )
        for (current in missing + updated) {
            val before = Json.encodeToString(current)
            if (current in missing) assertFailsWith<CourseEditConflictException> {
                CourseEditing.save(current, create, unrelated.copy(id = "new", name = "New"))
            }
            assertFailsWith<CourseEditConflictException> { CourseEditing.save(current, captured, primary) }
            assertFailsWith<CourseEditConflictException> { CourseEditing.delete(current, captured) }
            assertFailsWith<CourseEditConflictException> { CourseEditing.deleteLesson(current, captured, primary.id, 0) }
            assertEquals(before, Json.encodeToString(current))
        }
    }

    @Test fun `creating and renaming cannot overwrite existing ids or names`() {
        assertNull(CourseEditing.combinedCourse(create))
        assertFailsWith<CourseEditConflictException> {
            CourseEditing.save(initial, create, unrelated.copy(name = "New name"))
        }
        val rename = CourseEditing.editTarget(initial, plan.id, unrelated.id)
        for (target in listOf(create, rename)) {
            val conflict = assertFailsWith<CourseNameConflictException> {
                CourseEditing.save(initial, target, primary.copy(id = "new", name = " ｍAth "))
            }
            assertEquals(listOf(primary.id, secondary.id), conflict.courseIds)
        }
    }

    @Test fun `a concurrent namesake prevents overwrites and survives deletion of captured records`() {
        val extra = primary.copy(id = "new", credits = "5")
        val changed = unrelated.copy(credits = "6")
        val current = initial.withCourses(extra, primary, changed, secondary)
        val failure = assertFailsWith<CourseNameConflictException> { CourseEditing.save(current, captured, primary) }
        assertEquals(listOf(extra.id), failure.courseIds)
        assertEquals(current.withCourses(extra, changed), CourseEditing.delete(current, captured))

        val saved = CourseEditing.deleteLesson(current, captured, secondary.id, 0)
        val survivor = saved.plan!!.courses[1]
        assertEquals(primary, survivor.copy(extra = primary.extra))
        assertTrue(survivor.extra.values.containsAll(primary.extra.values + secondary.extra.values + secondary.credits))
        assertEquals(current.withCourses(extra, survivor, changed), saved)
    }

    @Test fun `a new course in a different plan receives a color without recoloring older entries`() {
        val uncolored = unrelated.copy(color = 0)
        val shared = unrelated.copy(id = "shared", name = "Geography", color = primary.color)
        val state = initial.withCourses(uncolored, shared)
        val clock = Lesson(weeks = listOf(1, 2), weekday = 2, startTime = "14:10", endTime = "15:20")
        val fixed = clock.copy(weeks = emptyList(), date = "2026-09-15", note = "One-off")
        val pending = Lesson(weeks = listOf(2), weekday = 0, teacher = "Ada", unscheduled = true)
        val dual = recurring.copy(date = "2026-09-07", startTime = "08:00", endTime = "09:40")
        val draft = primary.copy(color = 0, lessons = listOf(recurring, clock, fixed, pending, dual))
        for (input in listOf(draft, draft.copy(color = primary.color))) {
            val saved = CourseEditing.save(state, create, input)
            val color = saved.plan!!.courses.last().color
            if (input.color == 0) assertNotEquals(0, color) else assertEquals(input.color, color)
            assertEquals(state.withCourses(uncolored, shared, input.copy(color = color)), saved)
        }
    }

    @Test fun `invalid drafts are rejected in validation and save without changing the source`() {
        val invalidLessons = listOf(
            recurring.copy(weeks = emptyList()), recurring.copy(weeks = listOf(0)), recurring.copy(weeks = listOf(-1)),
            recurring.copy(weeks = listOf(99)), recurring.copy(weekday = 0), recurring.copy(weekday = 8),
            recurring.copy(startPeriod = null), recurring.copy(endPeriod = null), recurring.copy(startPeriod = 0),
            recurring.copy(startPeriod = 3, endPeriod = 2), recurring.copy(endPeriod = 5),
            recurring.copy(startPeriod = null, endPeriod = null),
            recurring.copy(startPeriod = null, endPeriod = null, startTime = "09:00"),
            recurring.copy(startPeriod = null, endPeriod = null, endTime = "10:00"),
            recurring.copy(startPeriod = null, endPeriod = null, startTime = "25:00", endTime = "26:00"),
            recurring.copy(startPeriod = null, endPeriod = null, startTime = "10:00", endTime = "10:00"),
            recurring.copy(startPeriod = null, endPeriod = null, startTime = "11:00", endTime = "10:00"),
            recurring.copy(startPeriod = null, endPeriod = null, startTime = "09:00:01", endTime = "10:00"),
            recurring.copy(startTime = "09:00", endTime = "10:00"),
            recurring.copy(weeks = emptyList(), date = "2026-02-30"),
            recurring.copy(weeks = emptyList(), date = "2026-09-06"),
            recurring.copy(weeks = emptyList(), date = "2026-09-28"),
            recurring.copy(unscheduled = true),
            Lesson(weeks = emptyList(), weekday = 0, unscheduled = true),
            Lesson(weeks = listOf(1), weekday = 0, date = "2026-09-07", unscheduled = true),
            Lesson(weeks = listOf(1), weekday = 0, startTime = "09:00", endTime = "10:00", unscheduled = true),
        )
        val valid = unrelated.copy(id = "new-course", name = "New course")
        val invalidDrafts = invalidLessons.map { valid.copy(lessons = listOf(it)) } + listOf(
            valid.copy(id = " "), valid.copy(name = " \t "), valid.copy(lessons = emptyList()), valid.copy(name = "x".repeat(301)),
        )
        val target = CourseEditing.newTarget(initial, plan.id)
        val before = Json.encodeToString(initial)

        invalidDrafts.forEachIndexed { index, draft ->
            val errors = CourseEditing.validateDraft(draft, semester)
            assertTrue("Invalid draft $index was accepted", errors.isNotEmpty())
            val failure = assertFailsWith<CourseDraftValidationException> { CourseEditing.save(initial, target, draft) }
            assertTrue("Invalid draft $index did not expose validation errors", failure.errors.isNotEmpty())
            assertEquals(before, Json.encodeToString(initial))
        }
    }

    @Test fun `metadata survives consecutive source deletions without restoring any deleted lesson`() {
        val finalSource = primary.copy(id = "math-c", credits = "四学分",
            extra = mapOf("Department" to "Arts", "其他学分记录" to "来源学分说明"),
            lessons = listOf(recurring.copy(teacher = "Teacher C", weeks = listOf(3))))
        val state = initial.withCourses(primary, unrelated, secondary, finalSource)
        val firstTarget = CourseEditing.editTarget(state, plan.id, primary.id)
        val afterFirst = CourseEditing.deleteLesson(state, firstTarget, primary.id, 0)
        val secondTarget = CourseEditing.editTarget(afterFirst, plan.id, secondary.id)

        val saved = CourseEditing.deleteLesson(afterFirst, secondTarget, secondary.id, 0)

        val survivor = saved.plan!!.courses.single { it.id == finalSource.id }
        assertEquals(finalSource.lessons, survivor.lessons)
        assertEquals(finalSource.color, survivor.color)
        assertEquals(finalSource.credits, survivor.credits)
        assertTrue(survivor.extra.values.containsAll(primary.extra.values + secondary.extra.values + finalSource.extra.values))
        assertTrue(survivor.extra.values.containsAll(listOf(primary.credits, secondary.credits)))
        assertEquals(listOf(unrelated.id, finalSource.id), saved.plan!!.courses.map { it.id })
        assertEquals(otherPlan, saved.plans.last())
        assertEquals(listOf(primary, unrelated, secondary, finalSource), state.plan!!.courses)
    }

    @Test fun `delete by source index preserves duplicates and leaves an empty plan available`() {
        val last = recurring.copy(note = "Last")
        val repeated = primary.copy(lessons = listOf(recurring, recurring, last))
        val source = initial.withCourses(repeated, unrelated, secondary)
        val target = CourseEditing.editTarget(source, plan.id, primary.id)
        val saved = CourseEditing.deleteLesson(source, target, primary.id, 1)
        assertEquals(source.withCourses(primary.copy(lessons = listOf(recurring, last)), unrelated, secondary), saved)
        for ((id, index) in listOf(primary.id to -1, primary.id to 3, unrelated.id to 0, "missing" to 0)) {
            assertFailsWith<CourseEditConflictException> { CourseEditing.deleteLesson(source, target, id, index) }
        }

        val single = initial.withCourses(primary)
        val finalTarget = CourseEditing.editTarget(single, plan.id, primary.id)
        assertEquals(single.withCourses(), CourseEditing.deleteLesson(single, finalTarget, primary.id, 0))
    }
}
