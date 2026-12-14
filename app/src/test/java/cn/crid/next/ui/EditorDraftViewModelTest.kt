package cn.crid.next.ui

import androidx.lifecycle.SavedStateHandle
import cn.crid.next.core.*
import org.junit.Assert.*
import org.junit.Test
import java.time.LocalDate
import java.time.YearMonth

class EditorDraftViewModelTest {
    private val semester = Semester("term", "Autumn", "2026-09-07", "2026-10-04", 4,
        listOf(Period(1, "08:00", "08:45"), Period(2, "08:55", "09:40")))
    private val lessons = listOf(
        Lesson(listOf(1, 3), 1, 1, 2, teacher = "Ada", location = "A101", note = "Lecture"),
        Lesson(listOf(2, 4), 1, 1, 2, teacher = "Emmy", location = "B102", note = "Seminar"),
    )
    private val course = Course("course", "Algebra", 0xff123456.toInt(), "3.5",
        linkedMapOf("Course code" to "M101", "Other credits" to "2"), lessons)
    private val target = CourseEditTarget("plan", semester.id, listOf(course))
    private val text = UiText(Language.EN)

    @Test fun examDraftKeepsAClockDateAndSeatSeparateFromEditableNotes() {
        val lesson = newEditorLesson(semester, LocalDate.of(2026, 9, 16), isExam = true)
            .copy(note = "座位号：007\nBring ID\nUse the north entrance")
        assertEquals("2026-09-16", lesson.date)
        assertEquals(3, lesson.weekday)
        assertTrue(lesson.weeks.isEmpty())
        assertNull(lesson.startPeriod)
        assertEquals("007", lesson.examSeat())
        assertEquals("Bring ID\nUse the north entrance", lesson.withExamDetails(seat = "").note)
        assertEquals("座位号：007\nBring a pencil", lesson.withExamDetails(notes = "Bring a pencil").note)

        val exam = course.copy(isExam = true, lessons = listOf(lesson))
        val draft = EditorDraft.from(exam)
        assertEquals(exam, draft.course())
        assertNull(editorValidationError(draft, semester, text))
        for (invalid in listOf(lessons.first(), lesson.copy(weeks = listOf(2)), lesson.copy(date = null),
            lesson.copy(unscheduled = true), lesson.copy(startPeriod = 1, endPeriod = 1))) {
            assertNotNull(editorValidationError(draft.copy(lessons = listOf(EditorLesson(invalid))), semester, text))
        }
    }

    @Test fun largeDraftSerializesOnlyWhenCheckpointedAndRetainsTheFinalKeystroke() {
        val handle = SavedStateHandle()
        val first = EditorDraftViewModel(handle)
        first.prepare("large", target, semester, null)
        first.edit { draft -> draft.copy(lessons = List(200) { index ->
            EditorLesson(lessons[index % lessons.size].copy(note = "Lab assignment $index"))
        }) }
        repeat(100) { index -> first.edit { it.copy(name = "Applied mathematics $index") } }
        assertNull(handle.get<Any>("course_editor_session"))
        val snapshot = first.checkpoint()
        assertTrue(snapshot is ByteArray)
        val restored = EditorDraftViewModel(SavedStateHandle(mapOf("course_editor_session" to snapshot)))
        assertEquals(first.draft, restored.draft)
        restored.prepare("large", target.copy(expectedCourses = emptyList()), semester, null)
        assertEquals(target, restored.target)
        assertTrue(restored.dirty)
        assertEquals("Applied mathematics 99", restored.draft?.name)
        assertEquals(200, restored.draft?.lessons?.size)
        first.clear()
        assertNull(first.checkpoint())
        first.prepare("fresh", CourseEditTarget("plan", semester.id), semester, null)
        assertFalse(first.dirty)
    }

    @Test fun validationCatchesEmptyWeeksReversedTimesAndDuplicateDetailNames() {
        val base = EditorDraft.from(course)
        assertNull(editorValidationError(base, semester, text))
        assertTrue(editorValidationError(base.copy(lessons = listOf(EditorLesson(lessons.first().copy(weeks = emptyList())))), semester, text)!!.contains("teaching weeks"))
        assertTrue(editorValidationError(base.copy(lessons = listOf(EditorLesson(lessons.first().copy(
            startPeriod = null, endPeriod = null, startTime = "10:00", endTime = "09:00")))), semester, text)!!.contains("end time"))
        assertTrue(editorValidationError(base.copy(extra = listOf(EditorExtra("Code", "A"), EditorExtra("Code", "B"))), semester, text)!!.contains("different name"))
    }

    @Test fun switchingFromSpecificDatesUsesTheSameWeekDefaultsAndPreservesExistingWeeks() {
        val sundaySemester = semester.copy(startDate = "2026-09-06", endDate = "2026-10-03")
        listOf(semester, sundaySemester).forEach { term ->
            val date = LocalDate.parse(term.startDate)
            assertEquals(term.startDate, newEditorLesson(term, date.minusDays(1)).date)
            assertEquals((1..4).toList(), newEditorLesson(term).weeks)
            val dated = newEditorLesson(term, date).copy(teacher = "Sofia", location = "A103", note = "Reading")
            val weekly = changeEditorLessonMode(dated, "weekly", term, date)
            val pending = changeEditorLessonMode(dated, "pending", term, date)
            assertEquals(listOf(1, 2, 3, 4), weekly.weeks)
            assertEquals(listOf(1, 2, 3, 4), pending.weeks)
            assertNull(weekly.date)
            assertTrue(pending.unscheduled)
            assertEquals(0, pending.weekday)
            assertEquals("Sofia", pending.teacher)
            assertEquals("A103", weekly.location)
            assertEquals("Reading", weekly.note)
            val legacy = pending.copy(weeks = listOf(1, 3, 5))
            assertEquals(listOf(1, 3, 5), changeEditorLessonMode(legacy, "weekly", term, date).weeks)
            assertEquals(listOf(1, 3, 5), changeEditorLessonMode(legacy, "date", term, date).weeks)
        }
    }

    @Test fun legacyBoundaryWeeksCanBeReselectedAfterRecreationWithoutAppearingOnNewArrangements() {
        val legacyCourse = course.copy(lessons = listOf(lessons.first().copy(weeks = listOf(1, 3, 5))))
        val legacyTarget = target.copy(expectedCourses = listOf(legacyCourse))
        val handle = SavedStateHandle()
        val first = EditorDraftViewModel(handle)
        first.prepare("legacy", legacyTarget, semester, null)
        val rowId = first.draft!!.lessons.single().rowId
        first.editLesson(rowId) { it.copy(weeks = listOf(1, 3)) }
        val restored = EditorDraftViewModel(SavedStateHandle(mapOf("course_editor_session" to first.checkpoint())))
        val restoredEntry = restored.draft!!.lessons.single()
        assertEquals(listOf(1, 2, 3, 4, 5), editorWeekChoices(semester, restoredEntry))
        restored.editLesson(rowId) { it.copy(weeks = it.weeks + 5) }
        assertNull(editorValidationError(restored.draft!!, semester, text))
        assertEquals(listOf(1, 3, 5), restored.draft!!.course().lessons.single().weeks)

        val fresh = EditorLesson(newEditorLesson(semester))
        assertFalse(5 in editorWeekChoices(semester, fresh))
        val invalidNewWeek = restored.draft!!.copy(lessons = listOf(fresh.copy(lesson = fresh.lesson.copy(weeks = listOf(5)))))
        assertTrue(editorValidationError(invalidNewWeek, semester, text)!!.contains("within this semester"))
    }

    @Test fun exportRangeClampsToCalendarBoundsAfterTheTermChanges() {
        val draft = ExportDraftViewModel()
        val legacy = semester.copy(startDate = "2026-09-09", endDate = "2027-01-12", weeks = 18)
        val afterTerm = LocalDate.of(2027, 4, 1)
        draft.prepare(legacy, false, afterTerm)
        assertEquals(19, draft.fromWeek.intValue)
        draft.prepare(legacy.copy(endDate = "2026-12-01"), false, afterTerm)
        assertEquals(LocalDate.of(2026, 12, 1), draft.fromDay.value)
        assertEquals(draft.fromDay.value, draft.toDay.value)
        assertEquals(13, draft.fromWeek.intValue)
        assertEquals(YearMonth.of(2026, 12), draft.toMonth.value)
    }
}
