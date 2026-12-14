package cn.crid.next

import android.content.Intent
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.core.content.FileProvider
import androidx.test.platform.app.InstrumentationRegistry
import cn.crid.next.core.AppState
import cn.crid.next.core.Course
import cn.crid.next.core.Language
import cn.crid.next.core.Lesson
import cn.crid.next.core.Period
import cn.crid.next.core.Plan
import cn.crid.next.core.Semester
import cn.crid.next.core.Settings
import cn.crid.next.data.AppRepository
import kotlinx.coroutines.runBlocking
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Rule
import org.junit.Test
import java.io.File
import java.time.DayOfWeek
import java.time.LocalDate
import java.time.temporal.TemporalAdjusters

/** Exercise the activity's file handling, preview, transaction and weekly view without a portal login. */
class ExamImportInstrumentedTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext

    @Test fun sharingAnExamTwicePreservesTheClassAndShowsOnlyTheScheduledWeek() {
        val monday = LocalDate.now().with(TemporalAdjusters.previousOrSame(DayOfWeek.MONDAY))
        val examDate = monday.plusDays(2)
        val term = Semester(name = "Current term", startDate = monday.minusWeeks(1).toString(),
            endDate = monday.plusDays(13).toString(), weeks = 3, periods = listOf(Period(1, "08:00", "08:45")))
        val regular = Course(name = "Algebra", color = 0xff2864a0.toInt(), lessons = listOf(
            Lesson(weeks = listOf(1, 2, 3), weekday = 1, startPeriod = 1, endPeriod = 1, location = "A101", teacher = "Ada")))
        val plan = Plan(semesterId = term.id, name = "My timetable", courses = listOf(regular))
        val repository = AppRepository.get(context)
        val previous = repository.state.value
        val initial = Intent(compose.activity.intent)
        try {
            runBlocking {
                repository.update { AppState(listOf(term), listOf(plan), term.id, plan.id,
                    Settings(language = Language.EN, holidaysEnabled = false)) }
            }
            compose.waitForIdle()
            val input = "课程名称\t课程代码\t考试日期\t考试时间\t考试地点\t座位号\n" +
                "Algebra\tMATH101\t$examDate\t09:00-10:30\tB202\t007\n"
            importFile(input, Intent.ACTION_SEND, repository)
            val saved = repository.state.value
            val merged = saved.plans.single()
            assertEquals(plan.id, saved.selectedPlanId)
            assertEquals(plan.id, merged.id)
            assertEquals(plan.name, merged.name)
            assertEquals(regular, merged.courses.single { !it.isExam })
            val exam = merged.courses.single { it.isExam }
            assertEquals(regular.name, exam.name)
            assertEquals("MATH101", exam.extra["课程代码"])
            assertEquals(Lesson(date = examDate.toString(), weekday = 3, startTime = "09:00",
                endTime = "10:30", location = "B202", note = "座位号：007"), exam.lessons.single())

            // Open a second copy through the other entry point. The original IDs must also survive.
            importFile(input, Intent.ACTION_VIEW, repository)
            assertEquals(saved, repository.state.value)
            compose.onNodeWithTag("nav_week").performClick()
            assertWeek(2, hasExam = true)
            compose.onNodeWithTag("week_previous").performClick()
            assertWeek(1, hasExam = false)
            compose.onNodeWithTag("nav_week").performClick()
            assertWeek(2, hasExam = true)
            compose.onNodeWithTag("week_next").performClick()
            assertWeek(3, hasExam = false)
        } finally {
            compose.runOnUiThread { compose.activity.intent = initial }
            runBlocking { repository.update { previous } }
        }
    }

    private fun importFile(input: String, action: String, repository: AppRepository) {
        val before = repository.state.value
        val directory = File(context.cacheDir, "browser-downloads").apply { mkdirs() }
        val file = File.createTempFile("exam-", ".tsv", directory)
        try {
            file.writeText(input)
            val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
            val mime = "text/tab-separated-values"
            val intent = Intent(context, MainActivity::class.java).setAction(action)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            if (action == Intent.ACTION_SEND) intent.setType(mime).putExtra(Intent.EXTRA_STREAM, uri)
            else intent.setDataAndType(uri, mime)
            compose.runOnUiThread { instrumentation.callActivityOnNewIntent(compose.activity, intent) }
            compose.waitUntil(15_000) {
                compose.onAllNodes(hasTestTag("confirm_import") and isEnabled()).fetchSemanticsNodes().isNotEmpty()
            }
            assertFalse(file.exists())
            compose.onNodeWithTag("exam_preview").performScrollTo().assertIsDisplayed()
            // Today may also show this week's exam behind the second preview.
            compose.onNode(hasText("007", substring = true) and hasAnyAncestor(hasTestTag("exam_preview")),
                useUnmergedTree = true).performScrollTo().assertIsDisplayed()
            compose.onNodeWithText("Merge").performScrollTo().performClick()
            compose.onNodeWithText("New plan").assertIsDisplayed()
            compose.onNodeWithText("Replace").assertDoesNotExist()
            compose.onNode(hasText("Merge") and hasAnyAncestor(isPopup())).performClick()
            assertEquals("Reviewing an exam must leave the plan unchanged", before, repository.state.value)
            compose.onNodeWithTag("confirm_import").assertIsEnabled().performClick()
            compose.waitUntil(15_000) { compose.onAllNodesWithTag("import_success_done").fetchSemanticsNodes().isNotEmpty() }
            compose.onNodeWithTag("import_success_done").performScrollTo().performClick()
            compose.waitUntil(10_000) { compose.onAllNodesWithTag("import_surface").fetchSemanticsNodes().isEmpty() }
        } finally {
            file.delete()
        }
    }

    private fun assertWeek(number: Int, hasExam: Boolean) {
        compose.waitForIdle()
        compose.onNodeWithTag("week_current").assertTextContains("Week $number")
        compose.onNodeWithTag("course_tile_0_0").assertIsDisplayed().assertTextContains("Algebra")
        val wednesday = compose.onNodeWithTag("course_tile_2_0")
        if (hasExam) {
            wednesday.assertIsDisplayed().assertTextContains("Algebra")
                .assertContentDescriptionContains("Exam", substring = true)
                .assertContentDescriptionContains("09:00–10:30", substring = true)
        } else wednesday.assertDoesNotExist()
    }
}
