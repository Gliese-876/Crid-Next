package cn.crid.next.ui

import androidx.activity.compose.setContent
import androidx.compose.runtime.mutableStateOf
import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import cn.crid.next.MainActivity
import cn.crid.next.core.*
import cn.crid.next.data.AppRepository
import kotlinx.coroutines.runBlocking
import org.junit.Rule
import org.junit.Test
import java.time.Clock
import java.time.LocalDate
import java.time.LocalTime
import java.time.ZoneOffset

class LiveScheduleJourneyInstrumentedTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()

    @Test fun aMergedClassBreakAndAnOverlappingExamStayConsistentAcrossScreens() {
        val repository = AppRepository.get(compose.activity)
        val original = repository.state.value
        val monday = LocalDate.of(2026, 9, 7)
        val term = Semester("term", "Autumn", monday.minusWeeks(2).toString(), "2026-09-20", 4,
            listOf(Period(1, "08:00", "08:45"), Period(2, "09:00", "09:45")))
        val lecture = Course(name = "Algebra", lessons = (1..2).map { Lesson(listOf(3), 1, it, it, location = "A101") })
        val exam = Course(name = lecture.name, isExam = true, lessons = listOf(
            Lesson(date = monday.toString(), startTime = "09:05", endTime = "09:35", location = "B202", note = "座位号：007")))
        val plan = Plan("p", term.id, "Plan", listOf(lecture, exam))
        val state = AppState(listOf(term), listOf(plan), term.id, plan.id,
            Settings(language = Language.EN, holidaysEnabled = false, holidayAutoUpdate = false))
        fun at(time: String, day: Long) = Clock.fixed(
            monday.plusDays(day).atTime(LocalTime.parse(time)).toInstant(ZoneOffset.UTC), ZoneOffset.UTC)
        val clock = mutableStateOf(at("23:59", -8))
        fun tag(name: String) = compose.onNodeWithTag(name, useUnmergedTree = true)
        fun badge(parent: String) = compose.onNode(hasTestTag("in_progress") and hasAnyAncestor(hasTestTag(parent)),
            useUnmergedTree = true)
        fun advance(time: String, day: Long = 0) {
            compose.runOnIdle { clock.value = at(time, day) }
            compose.waitForIdle()
        }
        val inClass = SemanticsMatcher.expectValue(SemanticsProperties.StateDescription, "In class")
        try {
            runBlocking { repository.update { state } }
            compose.runOnUiThread {
                compose.activity.setContent {
                    AppMotionHost { CridApp(repository, incomingDate = monday.toString(), clock = clock.value) }
                }
            }
            tag("today_status_title").assertTextEquals("Schedule for this day")
            compose.onNodeWithTag("nav_week").performClick()
            repeat(2) { compose.onNodeWithTag("week_next").performClick() }
            advance("00:00", -7)
            // Viewing week three deliberately survives the rollover into week two.
            compose.onNode(hasText("Week 3") and hasAnyAncestor(hasTestTag("week_switcher")), true).assertExists()
            tag("current_day").assertDoesNotExist()
            compose.onNodeWithTag("nav_week").performClick()
            advance("23:59", -1)
            tag("current_day").assertExists()
            advance("00:00")
            tag("current_day").assertExists()
            advance("08:00")
            compose.onNodeWithTag("nav_today").performClick()
            tag("today_course_0").assert(inClass)
            advance("08:45")
            tag("today_status_title").assertTextEquals("Between classes")
            tag("today_course_0").assert(SemanticsMatcher.keyNotDefined(SemanticsProperties.StateDescription))
            tag("today_next_0_detail").assertTextContains("09:00", substring = true)
            tag("today_next_wait").assertTextEquals("In 15 min")
            advance("09:00")
            tag("today_course_0").assert(inClass)
            advance("09:05")
            tag("today_status_title").assertTextEquals("Exam in progress")
            tag("today_current_0_detail").assertTextContains("Seat 007", substring = true)
            tag("today_course_1").assert(hasStateDescription("Exam in progress"))
            tag("today_course_0").assert(inClass)

            runBlocking { repository.update { it.copy(settings = it.settings.copy(theme = ThemeMode.DARK)) } }
            compose.onNodeWithTag("nav_week").performClick()
            fun assertWeeklyProgress(elapsed: Int) {
                tag("weekly_progress").assertContentDescriptionEquals("Weekly progress, $elapsed of 90 minutes elapsed")
                    .assertRangeInfoEquals(androidx.compose.ui.semantics.ProgressBarRangeInfo(elapsed / 90f, 0f..1f))
            }
            assertWeeklyProgress(50)
            compose.onNodeWithTag("week_next").performClick()
            assertWeeklyProgress(50)
            compose.onNodeWithTag("nav_week").performClick()
            advance("08:45")
            assertWeeklyProgress(45)
            advance("08:59")
            assertWeeklyProgress(45)
            advance("09:35")
            assertWeeklyProgress(80)

            compose.onNodeWithTag("action_more").performClick()
            compose.onNodeWithTag("action_manage_courses").performClick()
            badge("managed_course_0").assertTextEquals("In class")
            badge("managed_course_1").assertDoesNotExist()
            tag("managed_course_0").performClick()
            badge("teaching_record_0").assertDoesNotExist()
            badge("teaching_record_1").assertTextEquals("In class")
            compose.onNodeWithTag("edit_course").performClick()
            badge("editor_lesson_1").assertTextEquals("In class")
            advance("09:45")
            badge("editor_lesson_1").assertDoesNotExist()
        } finally {
            runBlocking { repository.update { original } }
        }
    }
}
