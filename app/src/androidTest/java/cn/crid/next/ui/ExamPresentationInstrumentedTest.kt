package cn.crid.next.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.unit.dp
import cn.crid.next.core.Course
import cn.crid.next.core.Language
import cn.crid.next.core.Lesson
import cn.crid.next.core.Occurrence
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import java.time.LocalDate
import java.time.LocalTime

class ExamPresentationInstrumentedTest {
    @get:Rule val compose = createComposeRule()

    @Test fun overlappingExamAndClassShareOneNarrowTargetAndSitSideBySideWhenWide() {
        val date = LocalDate.of(2027, 1, 4)
        val lesson = Lesson(date = date.toString(), startTime = "08:00", endTime = "09:40")
        val course = Course(name = "Math", lessons = listOf(lesson))
        val regular = Occurrence(course, lesson, date, LocalTime.of(8, 0), LocalTime.of(9, 40), 1)
        val exam = regular.copy(course = course.copy(id = "exam", isExam = true))
        val group = timetableGroups(listOf(regular, exam)).single()
        var selected: TimetableGroup? = null
        var wide by mutableStateOf(false)
        compose.setContent {
            MaterialTheme {
                Row(Modifier.statusBarsPadding()) {
                    val metrics = rememberWeekTileMetrics()
                    val width = if (wide) 80.dp else 44.dp
                    for (part in group.inLanes(if (wide) 2 else 1)) {
                        WeekCourseTile(part, UiText(Language.EN), width, 160.dp, metrics,
                            Modifier.width(width).testTag("lane_${part.lane}"), null) { selected = part }
                    }
                }
            }
        }
        compose.onNodeWithTag("lane_0").performClick()
        compose.onNodeWithTag("lane_1").assertDoesNotExist()
        compose.runOnIdle { assertEquals(group, selected); wide = true }
        val a = compose.onNodeWithTag("lane_0").fetchSemanticsNode().boundsInRoot
        val b = compose.onNodeWithTag("lane_1").fetchSemanticsNode().boundsInRoot
        assertTrue(a.right <= b.left && a.top == b.top && a.bottom == b.bottom)
        compose.onNodeWithContentDescription("Exam · Math 08:00–09:40").assertIsDisplayed().performTouchInput { click() }
        compose.runOnIdle { assertEquals(exam, selected?.representative) }
        compose.onNodeWithContentDescription("Math 08:00–09:40").assertIsDisplayed().performTouchInput { click() }
        compose.runOnIdle { assertEquals(regular, selected?.representative) }
    }

    @Test fun sameNamedClassAndExamKeepDistinctTilesAndAgendaRowsAcrossThemes() {
        val lesson = Lesson(date = "2026-09-16", weekday = 3, startTime = "09:00", endTime = "11:00",
            location = "A101")
        val course = Course(name = "Math", lessons = listOf(lesson), color = 0xff2864a0.toInt())
        val regular = Occurrence(course, lesson, LocalDate.parse(lesson.date), LocalTime.of(9, 0), LocalTime.of(11, 0), 2)
        val event = lesson.copy(note = "座位号：007")
        val exam = regular.copy(course = course.copy(id = "exam", lessons = listOf(event), isExam = true), lesson = event)
        val text = UiText(Language.EN)
        var dark by mutableStateOf(false)
        var selected: Occurrence? = null
        compose.setContent {
            MaterialTheme(colorScheme = rememberAppColorScheme(dark = dark)) {
                    val measurer = rememberWeekTileMetrics()
                    Column(Modifier.statusBarsPadding()) {
                        Row {
                            for (item in listOf(regular, exam)) {
                                val group = timetableGroups(listOf(item)).single()
                                WeekCourseTile(group, text, 44.dp, 176.dp, measurer,
                                    Modifier.width(44.dp).testTag(if (item.course.isExam) "exam_tile" else "class_tile"),
                                    selectedOrigin = null) { selected = item }
                            }
                        }
                        TodayAgenda(DayAgenda(regular.date, listOf(regular, exam)), emptyList(), text, null) { item, _ -> selected = item }
                    }
            }
        }
        for (night in listOf(false, true)) {
            compose.runOnIdle { dark = night }
            compose.onNodeWithTag("exam_tile").assertContentDescriptionContains("Exam", substring = true)
            compose.onNodeWithText("EX", useUnmergedTree = true).assertDoesNotExist()
            compose.onNodeWithText("Exam", useUnmergedTree = true).assertDoesNotExist()
            val seat = hasText("Seat 007", substring = true)
            compose.onNode(seat and hasAnyAncestor(hasTestTag("exam_tile")), useUnmergedTree = true).assertIsDisplayed()
            compose.onNode(seat and hasAnyAncestor(hasTestTag("today_agenda")), useUnmergedTree = true).assertIsDisplayed()
            compose.onAllNodesWithTag("exam_symbol", useUnmergedTree = true).assertCountEquals(2)
            // The warm paper tone remains distinguishable even below the last line of text.
            val normal = compose.onNodeWithTag("class_tile").captureToImage().toPixelMap()
            val paper = compose.onNodeWithTag("exam_tile").captureToImage().toPixelMap()
            var different = 0
            for (y in normal.height * 3 / 4 until normal.height * 9 / 10) {
                for (x in normal.width / 6 until normal.width * 5 / 6) {
                    if (normal[x, y] != paper[x, y]) different++
                }
            }
            assertTrue(different > 0)
            compose.onNodeWithTag("exam_tile").performClick()
            compose.runOnIdle { assertEquals(exam, selected) }
            compose.onNodeWithTag("class_tile").performClick()
            compose.runOnIdle { assertEquals(regular, selected) }
        }
    }
}
