package cn.crid.next

import android.content.Intent
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.v2.createAndroidComposeRule
import androidx.core.content.FileProvider
import androidx.test.platform.app.InstrumentationRegistry
import cn.crid.next.core.*
import cn.crid.next.data.AppRepository
import cn.crid.next.data.Defaults
import java.io.File
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test

/** Import an actual workbook, append an exam and restore the exported plan into a second copy. */
class ScheduleRoundTripInstrumentedTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()
    private val instrumentation = InstrumentationRegistry.getInstrumentation()
    private val context = instrumentation.targetContext
    private val repository by lazy { AppRepository.get(context) }
    private fun fromDisk() = Json.decodeFromString<AppState>(File(context.filesDir, "timetables-v1.json").readText())

    @Test fun backupAndRestoreKeepOriginalArrangementsWhenTheAgendaGroupsPeriods() {
        val initial = Intent(compose.activity.intent)
        val previous = repository.state.value
        try {
            val term = Defaults.semester()
            runBlocking {
                repository.update { AppState(semesters = listOf(term), selectedSemesterId = term.id,
                    settings = Settings(language = Language.EN, holidaysEnabled = false)) }
            }
            compose.waitForIdle()
            val filename = "北京师范大学珠海校区2026-2027学年秋季学期学生课表.xls"
            openAndConfirm(".xls", instrumentation.context.assets.open(filename).use { it.readBytes() })
            val original = fromDisk().plans.single()
            val course = original.courses.single { it.name == "Python 合成课甲" }
            assertEquals(listOf(5 to 6, 7 to 7), course.lessons.map { it.startPeriod to it.endPeriod })
            assertEquals(2, original.courses.sumOf { it.lessons.count(Lesson::unscheduled) })
            compose.onNodeWithContentDescription("Python 合成课甲 13:30–16:15", substring = true)
                .performScrollTo().assertIsDisplayed()

            val exam = "课程名称\t考试日期\t考试时间\t考试地点\t座位号\n" +
                "Python合成课甲\t2026-09-09\t13:30-16:15\tRoom B\t007"
            openAndConfirm(".tsv", exam.toByteArray())
            val merged = fromDisk().plans.single()
            assertEquals(original.id, merged.id)
            assertEquals(original.courses, merged.courses.filterNot { it.isExam })
            assertEquals("座位号：007", merged.courses.single { it.isExam }.lessons.single().note)

            openAndConfirm(".crid.json", PlanCodec.encode(merged).toByteArray())
            // ActivityScenario tracks the launch intent. The file handler replaces it
            // after each share, so restore it before the old activity is destroyed.
            compose.runOnUiThread { compose.activity.intent = Intent(initial) }
            compose.activityRule.scenario.recreate()
            compose.waitForIdle()
            val slot = hasContentDescription("Python 合成课甲 13:30–16:15", substring = true)
            compose.onAllNodes(slot and hasAnyAncestor(hasTestTag("today_agenda"))).assertCountEquals(2)
            compose.onNode(hasText("Seat 007", substring = true) and hasAnyAncestor(hasTestTag("today_agenda")),
                useUnmergedTree = true).performScrollTo().assertIsDisplayed()
            val restored = fromDisk()
            assertEquals(repository.state.value, restored)
            assertEquals(2, restored.plans.size)
            assertEquals(merged, restored.plans.single { it.id == merged.id })
            val copy = requireNotNull(restored.plan)
            assertNotEquals(merged.id, copy.id)
            assertEquals(merged.courses.map { it.copy(id = "") }, copy.courses.map { it.copy(id = "") })
            assertTrue(copy.courses.none { item -> merged.courses.any { it.id == item.id } })
        } finally {
            compose.runOnUiThread { compose.activity.intent = initial }
            runBlocking { repository.update { previous } }
        }
    }

    private fun openAndConfirm(extension: String, content: ByteArray) {
        val before = fromDisk()
        val directory = File(context.cacheDir, "browser-downloads").apply { mkdirs() }
        val file = File.createTempFile("round-trip-", extension, directory)
        try {
            file.writeBytes(content)
            val uri = FileProvider.getUriForFile(context, "${context.packageName}.files", file)
            val intent = Intent(Intent.ACTION_VIEW, uri, context, MainActivity::class.java)
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                .putExtra("route", "today").putExtra("date", "2026-09-09")
            compose.runOnUiThread { instrumentation.callActivityOnNewIntent(compose.activity, intent) }
            compose.waitUntil(15_000) {
                compose.onAllNodes(hasTestTag("confirm_import") and isEnabled()).fetchSemanticsNodes().isNotEmpty()
            }
            assertEquals("Previewing $extension must leave the saved plans untouched", before, fromDisk())
            compose.onNodeWithTag("confirm_import").performClick()
            compose.waitUntil(15_000) { compose.onAllNodesWithTag("import_success_done").fetchSemanticsNodes().isNotEmpty() }
            compose.onNodeWithTag("import_success_done").performScrollTo().performClick()
            compose.waitUntil(10_000) { compose.onAllNodesWithTag("import_surface").fetchSemanticsNodes().isEmpty() }
        } finally {
            file.delete()
        }
    }
}
