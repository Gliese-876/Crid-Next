package cn.crid.next.ui

import androidx.compose.ui.test.assertIsNotSelected
import androidx.compose.ui.test.assertIsSelected
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performScrollTo
import androidx.compose.ui.test.assertRangeInfoEquals
import androidx.compose.ui.semantics.ProgressBarRangeInfo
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

    @Test fun switchingBetweenNamedThemesPreservesColorModeAndGlassAppearanceAcrossRecreation() {
        val repository = AppRepository.get(compose.activity)
        val saved = repository.state.value.settings
        try {
            runBlocking {
                repository.update { it.copy(settings = saved.copy(language = Language.EN, theme = ThemeMode.LIGHT,
                    liquidGlassEnabled = false, liquidGlassTinted = false, liquidGlassTintPercent = 50,
                    hapticFeedbackEnabled = false)) }
            }
            compose.onNodeWithTag("nav_settings").performClick()
            fun glass() = compose.onNodeWithText("Liquid Glass")
            fun material() = compose.onNodeWithText("Material Design Expressive")
            material().assertIsSelected()
            glass().assertIsNotSelected().performClick()
            compose.waitUntil(5_000) {
                repository.state.value.settings.let { it.liquidGlassEnabled && it.theme == ThemeMode.LIGHT }
            }

            compose.onNodeWithTag("nav_settings").assertIsSelected()
            glass().assertIsSelected()
            compose.onNodeWithText("Clear").assertIsSelected()
            fun intensity() = compose.onNodeWithTag("glass_tint_intensity")
            intensity().assertDoesNotExist()
            compose.onNodeWithText("Tinted").performClick()
            compose.waitUntil(5_000) { repository.state.value.settings.liquidGlassTinted }
            val revision = repository.reminderRevision
            intensity().performScrollTo().assertRangeInfoEquals(ProgressBarRangeInfo(50f, 1f..100f))
                .performSemanticsAction(SemanticsActions.SetProgress) { it(78f) }
            compose.waitUntil(5_000) { repository.state.value.settings.liquidGlassTintPercent == 78 }
            org.junit.Assert.assertEquals(revision, repository.reminderRevision)
            compose.onNodeWithText("Dark").performScrollTo().performClick()
            compose.waitUntil(5_000) {
                repository.state.value.settings.let { it.liquidGlassEnabled && it.theme == ThemeMode.DARK }
            }

            material().performScrollTo().assertIsNotSelected().performClick()
            compose.waitUntil(5_000) {
                repository.state.value.settings.let { !it.liquidGlassEnabled && it.theme == ThemeMode.DARK }
            }
            compose.activityRule.scenario.recreate()
            material().assertIsSelected()
            compose.onNodeWithText("Tinted").assertDoesNotExist()
            glass().performClick()
            compose.waitUntil(5_000) { repository.state.value.settings.liquidGlassEnabled }
            compose.onNodeWithText("Tinted").assertIsSelected()
            intensity().assertRangeInfoEquals(ProgressBarRangeInfo(78f, 1f..100f))
            compose.onNodeWithText("Clear").performClick()
            compose.waitUntil(5_000) { !repository.state.value.settings.liquidGlassTinted }
            intensity().assertDoesNotExist()
        } finally {
            runBlocking { repository.update { it.copy(settings = saved) } }
        }
    }

    @Test fun keyboardFocusFollowsTheSelectedPageAcrossChromeChangesAndReverseNavigation() {
        val repository = AppRepository.get(compose.activity)
        val saved = repository.state.value.settings
        try {
            runBlocking { repository.update { it.copy(settings = saved.copy(liquidGlassEnabled = false)) } }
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
            compose.onNodeWithTag("theme_liquid_glass").performClick()
            compose.waitUntil(5_000) { repository.state.value.settings.liquidGlassEnabled }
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
