package cn.crid.next.ui

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.statusBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.text.rememberTextMeasurer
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

    @Test fun overlappingExamAndClassRemainSeparateTouchTargetsInTheSameWeekColumn() {
        val date = LocalDate.of(2027, 1, 4)
        val lesson = Lesson(date = date.toString(), startTime = "08:00", endTime = "09:40")
        val course = Course(name = "Math", lessons = listOf(lesson))
        val regular = Occurrence(course, lesson, date, LocalTime.of(8, 0), LocalTime.of(9, 40), 1)
        val exam = regular.copy(course = course.copy(id = "exam", isExam = true))
        val group = timetableGroups(listOf(regular, exam)).single()
        var selected: Occurrence? = null
        var wide by mutableStateOf(false)
        compose.setContent {
            MaterialTheme {
                WeekEventBlock(group, UiText(Language.EN), if (wide) 160.dp else 44.dp, 160.dp,
                    rememberTextMeasurer(), Modifier.statusBarsPadding(), null) { part, _ ->
                    selected = part.courses.single().representative
                }
            }
        }
        for (tablet in listOf(false, true)) {
            compose.runOnIdle { wide = tablet }
            compose.onNodeWithContentDescription("Exam · Math 08:00–09:40").assertIsDisplayed().performTouchInput { click() }
            compose.runOnIdle { assertEquals(exam, selected) }
            compose.onNodeWithContentDescription("Math 08:00–09:40").assertIsDisplayed().performTouchInput { click() }
            compose.runOnIdle { assertEquals(regular, selected) }
        }
    }

    @Test fun sameNamedClassAndExamKeepDistinctTilesAndAgendaRowsAcrossThemes() {
        val lesson = Lesson(date = "2026-09-16", weekday = 3, startTime = "09:00", endTime = "11:00",
            location = "A101")
        val course = Course(name = "Math", lessons = listOf(lesson), color = 0xff2864a0.toInt())
        val regular = Occurrence(course, lesson, LocalDate.parse(lesson.date), LocalTime.of(9, 0), LocalTime.of(11, 0), 2)
        val event = lesson.copy(note = "座位号：007")
        val exam = regular.copy(course = course.copy(id = "exam", lessons = listOf(event), isExam = true), lesson = event)
        val text = UiText(Language.EN)
        var glass by mutableStateOf(false)
        var selected: Occurrence? = null
        compose.setContent {
            MaterialTheme(colorScheme = rememberAppColorScheme(dark = glass, liquidGlass = glass)) {
                CompositionLocalProvider(LocalLiquidGlassDark provides true.takeIf { glass }) {
                    val measurer = rememberTextMeasurer()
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
        }
        for (useGlass in listOf(false, true)) {
            compose.runOnIdle { glass = useGlass }
            compose.onNodeWithTag("exam_tile").assertContentDescriptionContains("Exam", substring = true)
            compose.onNodeWithText("EX", useUnmergedTree = true).assertIsDisplayed()
            compose.onNodeWithText("Exam", useUnmergedTree = true).assertIsDisplayed()
            val seat = hasText("Seat 007", substring = true)
            compose.onNode(seat and hasAnyAncestor(hasTestTag("exam_tile")), useUnmergedTree = true).assertIsDisplayed()
            compose.onNode(seat and hasAnyAncestor(hasTestTag("today_agenda")), useUnmergedTree = true).assertIsDisplayed()
            compose.onAllNodesWithTag("exam_badge", useUnmergedTree = true).assertCountEquals(2)
            // With identical course colors and no text in this strip, only the dotted texture differs.
            val normal = compose.onNodeWithTag("class_tile").captureToImage().toPixelMap()
            val dotted = compose.onNodeWithTag("exam_tile").captureToImage().toPixelMap()
            var different = 0
            for (y in normal.height * 3 / 4 until normal.height * 9 / 10) {
                for (x in normal.width / 6 until normal.width * 5 / 6) {
                    if (normal[x, y] != dotted[x, y]) different++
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
