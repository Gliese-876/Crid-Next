package cn.crid.next.ui

import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.semantics.SemanticsActions
import androidx.compose.ui.test.assertCountEquals
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.hasAnyAncestor
import androidx.compose.ui.test.hasTestTag
import androidx.compose.ui.test.isFocused
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.performSemanticsAction
import androidx.compose.ui.test.pressKey
import androidx.test.platform.app.InstrumentationRegistry
import cn.crid.next.MainActivity
import cn.crid.next.core.Language
import cn.crid.next.core.ThemeMode
import cn.crid.next.data.AppRepository
import kotlinx.coroutines.runBlocking
import org.junit.Rule
import org.junit.Test

class AppearanceSettingsInstrumentedTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()

    @Test fun systemLightAndDarkSurviveRecreationWithoutReschedulingAlerts() {
        val repository = AppRepository.get(compose.activity)
        val saved = repository.state.value.settings
        try {
            runBlocking {
                repository.update { it.copy(settings = saved.copy(language = Language.EN, theme = ThemeMode.LIGHT)) }
            }
            compose.onNodeWithTag("nav_settings").performClick()
            val revision = repository.reminderRevision
            compose.onNodeWithText("Light").assertIsSelected()
            for ((label, theme) in listOf("Dark" to ThemeMode.DARK, "System" to ThemeMode.SYSTEM, "Light" to ThemeMode.LIGHT)) {
                compose.onNodeWithText(label).assertIsNotSelected().performClick()
                compose.waitUntil(5_000) { repository.state.value.settings.theme == theme }
                compose.activityRule.scenario.recreate()
                compose.onNodeWithTag("nav_settings").assertIsSelected()
                compose.onNodeWithText(label).assertIsSelected()
                org.junit.Assert.assertEquals(revision, repository.reminderRevision)
            }
        } finally {
            runBlocking { repository.update { it.copy(settings = saved) } }
        }
    }

    @Test fun keyboardFocusFollowsTheSelectedPageAcrossChromeChangesAndReverseNavigation() {
        val repository = AppRepository.get(compose.activity)
        val saved = repository.state.value.settings
        try {
            runBlocking { repository.update { it.copy(settings = saved.copy(language = Language.EN, theme = ThemeMode.LIGHT)) } }
            InstrumentationRegistry.getInstrumentation().sendKeyDownUpSync(android.view.KeyEvent.KEYCODE_TAB)
            compose.onNodeWithTag("nav_today").performClick()
            compose.onNodeWithTag("action_add_course").performSemanticsAction(SemanticsActions.RequestFocus).assertIsFocused()
            compose.onNodeWithTag("nav_settings").performClick()
            fun assertNoOffscreenFocus(route: String) {
                val pageChild = hasAnyAncestor(hasTestTag("main_pager"))
                compose.onAllNodes(isFocused() and pageChild and !hasAnyAncestor(hasTestTag("page_$route")),
                    useUnmergedTree = true).assertCountEquals(0)
            }
            compose.onNodeWithTag("nav_settings").assertIsSelected()
            assertNoOffscreenFocus("settings")
            compose.onNodeWithText("Dark").performClick()
            compose.waitUntil(5_000) { repository.state.value.settings.theme == ThemeMode.DARK }
            compose.onNodeWithTag("nav_settings").assertIsSelected()
            assertNoOffscreenFocus("settings")
            compose.onNodeWithTag("nav_today").performSemanticsAction(SemanticsActions.RequestFocus)
                .performKeyInput { pressKey(Key.Enter) }
            compose.onNodeWithTag("nav_today").assertIsSelected().assertIsFocused()
            assertNoOffscreenFocus("today")
        } finally {
            runBlocking { repository.update { it.copy(settings = saved) } }
        }
    }
}
