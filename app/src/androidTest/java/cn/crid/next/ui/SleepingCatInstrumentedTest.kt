package cn.crid.next.ui

import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.test.assertContentDescriptionEquals
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertHasNoClickAction
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performClick
import cn.crid.next.core.Language
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test

class SleepingCatInstrumentedTest {
    @get:Rule val compose = createComposeRule()
    private val text = UiText(Language.ZH_CN)

    @Test fun threeTapsOpenTheCatAndTheCloseButtonRestoresAbout() {
        val taps = CatTaps()
        assertFalse(taps.tap(100))
        assertFalse(taps.tap(150))
        assertFalse(taps.tap(1200))
        assertFalse(taps.tap(1210))
        assertTrue(taps.tap(1220))
        compose.setContent { MaterialTheme { AboutScreen(text) {} } }
        val button = compose.onNodeWithTag("about_cat_trigger")
        repeat(2) { button.performClick() }
        compose.onNodeWithTag("sleeping_cat").assertDoesNotExist()
        button.performClick()
        compose.onNodeWithTag("nap_picture").assertIsDisplayed().assertContentDescriptionEquals("睡着的小猫").performClick()
        compose.onNodeWithTag("nap_close").performClick()
        compose.onNodeWithTag("sleeping_cat").assertDoesNotExist()
        button.assertIsDisplayed()
    }

    @Test fun reducedMotionKeepsTheIllustrationWithNoAnimationAction() {
        compose.setContent {
            CompositionLocalProvider(LocalMotionEnabled provides false) {
                MaterialTheme { SleepingCatDialog(text) {} }
            }
        }
        compose.onNodeWithTag("nap_picture").assertIsDisplayed().assertHasNoClickAction()
    }
}
