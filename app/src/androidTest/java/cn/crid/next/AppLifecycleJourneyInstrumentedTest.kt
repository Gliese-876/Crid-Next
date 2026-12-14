package cn.crid.next

import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.lifecycle.Lifecycle
import cn.crid.next.core.*
import cn.crid.next.data.AppRepository
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test

/** Use the real activity and repository, stopping before the system folder picker. */
class AppLifecycleJourneyInstrumentedTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()

    @Test fun exportSurvivesRecreationButNeverSubstitutesADeletedPlan() {
        val repository = AppRepository.get(compose.activity)
        val original = repository.state.value
        val term = Semester("term", "Autumn", "2026-09-07", "2026-10-04", 4, listOf(Period(1, "08:00", "08:45")))
        val lecture = Lesson(listOf(1), 1, 1, 1, location = "Room 101")
        val course = Course(name = "Geometry", lessons = listOf(
            lecture, lecture.copy(weeks = listOf(2), teacher = "Ada"),
            Lesson(listOf(3), weekday = 0, location = "Lab 202", unscheduled = true),
        ))
        val active = Plan("active", term.id, "Current plan", listOf(course))
        val alternate = Plan("other", term.id, "Earlier plan", emptyList())
        val initial = AppState(listOf(term), listOf(alternate, active), term.id, active.id,
            Settings(language = Language.EN, holidaysEnabled = false, holidayAutoUpdate = false))
        val saved = initial.copy(plans = listOf(active))

        fun open(action: String) {
            compose.onNodeWithTag("action_more").performClick()
            compose.onNodeWithTag(action).performClick()
            compose.waitForIdle()
        }
        fun choice() = compose.onNodeWithTag("export_semester_plan_${term.id}").performScrollTo()
        fun awaitPreview() {
            compose.waitUntil(15_000) {
                compose.onAllNodesWithTag("export_unit_summary").fetchSemanticsNodes().isNotEmpty()
            }
            compose.onNodeWithText("Save to folder").assertIsEnabled()
        }

        try {
            runBlocking { repository.update { initial } }
            compose.onNodeWithTag("nav_today").performClick()
            open("action_export")
            compose.onNodeWithText("Semester").performScrollTo().performClick()
            choice().assertTextContains(active.name).performClick()
            compose.onNodeWithText(alternate.name).performClick()
            compose.activityRule.scenario.recreate()
            choice().assertTextContains(alternate.name)
            awaitPreview()

            // A concurrent deletion while the window is stopped must invalidate the old preview.
            compose.activityRule.scenario.moveToState(Lifecycle.State.CREATED)
            runBlocking { repository.update { saved } }
            compose.activityRule.scenario.moveToState(Lifecycle.State.RESUMED)
            choice().assertTextContains("Choose course plan")
            compose.onNodeWithText("Save to folder").assertIsNotEnabled()
            choice().performClick()
            compose.onNodeWithText(active.name).performClick()
            awaitPreview()
            compose.onNodeWithContentDescription("Close export").performClick()
            compose.waitForIdle()

            // Identical visible slots collapse, but the pending arrangement still has its own room.
            open("action_manage_courses")
            val preview = hasAnyAncestor(hasTestTag("managed_course_0_arrangement_1"))
            for (field in listOf("Awaiting a time", "Lab 202")) {
                compose.onNode(hasText(field) and preview, useUnmergedTree = true).performScrollTo().assertIsDisplayed()
            }
            assertEquals(saved, repository.state.value)
        } finally {
            runBlocking { repository.update { original } }
        }
    }
}
