package cn.crid.next.ui

import androidx.compose.ui.semantics.SemanticsProperties
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import cn.crid.next.MainActivity
import cn.crid.next.core.*
import cn.crid.next.data.AppRepository
import cn.crid.next.data.Defaults
import kotlinx.coroutines.runBlocking
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import java.time.LocalDate

class GlassPageJourneysInstrumentedTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()
    private lateinit var repository: AppRepository
    private lateinit var saved: AppState

    @Before fun prepare() {
        repository = AppRepository.get(compose.activity)
        saved = repository.state.value
        val first = ScheduleEngine.weekStart(LocalDate.now())
        val semester = Defaults.semester().copy(startDate = first.minusWeeks(2).toString(),
            endDate = first.plusWeeks(15).plusDays(6).toString(), weeks = 18)
        val courses = (1..7).flatMap { day ->
            (1..12).map { period ->
                Course(name = "Class $day-$period", lessons = listOf(Lesson(weeks = (1..18).toList(),
                    weekday = day, startPeriod = period, endPeriod = period)))
            }
        }
        val plan = Plan(semesterId = semester.id, name = "Term", courses = CourseColors.assign(courses))
        runBlocking {
            repository.update { AppState(listOf(semester), listOf(plan), semester.id, plan.id,
                Settings(language = Language.EN, theme = ThemeMode.LIGHT, liquidGlassEnabled = true, holidaysEnabled = false)) }
        }
        compose.waitForIdle()
    }

    @After fun restore() {
        runBlocking { repository.update { saved } }
    }

    private fun node(tag: String) = compose.onNodeWithTag(tag)
    private fun bounds(tag: String) = node(tag).fetchSemanticsNode().boundsInRoot
    private fun offset(tag: String) = node(tag).fetchSemanticsNode().config[SemanticsProperties.VerticalScrollAxisRange].value()
    private fun setGlass(enabled: Boolean) {
        runBlocking { repository.update { it.copy(settings = it.settings.copy(liquidGlassEnabled = enabled)) } }
        compose.waitForIdle()
    }

    @Test fun todayAgendaTravelsUnderAPinnedDateAndReturnsToASeparateViewportWithoutGlass() {
        node("nav_today").performClick()
        val date = bounds("today_date")
        assertTrue(bounds("today_scroll").top < date.bottom)
        assertTrue(bounds("today_status_title").top >= date.bottom)
        node("today_scroll").performTouchInput { swipeUp() }
        compose.waitForIdle()
        val scrolled = offset("today_scroll")
        assertTrue(scrolled > 0f)
        assertEquals(date, bounds("today_date"))
        node("action_add_course").assertIsDisplayed().assertHasClickAction()
        setGlass(false)
        assertTrue(bounds("today_scroll").top >= bounds("today_date").bottom)
        assertTrue(offset("today_scroll") > 0f)
    }

    @Test fun weekCapsuleIsCompactAndAllThreeActionsOperateWhileTheDayHeaderStaysPinned() {
        node("nav_week").performClick()
        val group = bounds("week_glass_controls")
        val parent = bounds("week_switcher")
        assertEquals(parent.center.x, group.center.x, 1.1f)
        if (parent.width > 260f * compose.density.density) assertTrue(group.width < parent.width - 12 * compose.density.density)
        fun range() = node("week_current").fetchSemanticsNode().config[SemanticsProperties.Text].joinToString()
        for (tag in listOf("week_previous","week_current","week_next")) {
            node(tag).assertHasClickAction()
            assertTrue(bounds(tag).height >= 47.5f * compose.density.density)
        }
        val initial = range()
        val days = bounds("week_grid_header")
        node("week_next").performClick(); compose.waitForIdle()
        assertNotEquals(initial, range())
        node("week_previous").performClick(); compose.waitForIdle()
        assertEquals(initial, range())
        node("week_next").performClick()
        node("week_current").performClick(); compose.waitForIdle()
        assertEquals(initial, range())
        assertEquals(days, bounds("week_grid_header"))
        setGlass(false)
        node("week_glass_controls").assertDoesNotExist()
        node("week_previous").assertHasClickAction()
    }

    @Test fun aboutAndLicenseUseTheirOwnScrollablePageAndReturnToTheSameEntry() {
        node("nav_settings").performClick()
        node("settings_list").performScrollToNode(hasTestTag("about_entry"))
        node("about_entry").performClick()
        assertTrue(bounds("about_content").top < bounds("about_back").bottom)
        // The MIT text fits a large landscape window. Also open the longer
        // notices so every form factor exercises scrolling under the header.
        for (tag in listOf("about_license", "about_notices")) {
            node("about_content").performScrollToNode(hasTestTag(tag))
            val entry = bounds(tag)
            node(tag).performClick()
            val back = bounds("about_document_back")
            val page = node("about_document_content")
            assertTrue(bounds("about_document_content").top < back.bottom)
            node("about_license_text").assertIsDisplayed()
            val range = page.fetchSemanticsNode().config[SemanticsProperties.VerticalScrollAxisRange]
            if (tag == "about_notices" || range.maxValue() > 0f) {
                page.performTouchInput { swipeUp() }
                compose.waitForIdle()
                assertTrue("Scroll $tag", offset("about_document_content") > 0f)
            } else {
                assertTrue(bounds("about_license_text").bottom <= bounds("about_document_content").bottom)
            }
            assertEquals(back, bounds("about_document_back"))
            node("about_document_back").performClick()
            assertEquals(entry, bounds(tag))
        }
        node("about_back").performClick()
        node("settings_list").assertIsDisplayed()
    }
}
