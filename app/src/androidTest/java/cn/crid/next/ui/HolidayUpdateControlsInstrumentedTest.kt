package cn.crid.next.ui

import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import cn.crid.next.MainActivity
import cn.crid.next.core.HolidayCalendar
import cn.crid.next.core.Language
import cn.crid.next.core.Settings
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test

class HolidayUpdateControlsInstrumentedTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()

    @Test fun automaticAndManualRefreshAreIndependentAndNeverRequestAccessOnEntry() {
        var settings by mutableStateOf(Settings())
        var data by mutableStateOf(HolidayCalendar(year = 2027))
        var calls = 0
        val text = UiText(Language.EN)
        compose.activity.setContent {
            MaterialTheme {
                Column(Modifier.verticalScroll(rememberScrollState())) {
                    HolidayUpdateControls(settings, data, text, { settings = it }) {
                        calls++
                        data = data.copy(checkedAt = 1_800_000_000_000L, receivedYears = listOf(2026, 2027))
                    }
                }
            }
        }
        compose.onNodeWithTag("holiday_auto").assertIsOn().performClick().assertIsOff()
        compose.onNodeWithTag("holiday_calendar").assertIsOff()
        compose.onNodeWithTag("holiday_source").assertTextContains("Built-in dates through 2027")
        compose.runOnIdle { assertEquals(0, calls) }
        compose.onNodeWithTag("holiday_refresh").performScrollTo().performClick()
        compose.onNodeWithTag("holiday_source").assertTextContains("2026, 2027", substring = true)
        compose.onNodeWithTag("holiday_auto").assertIsOff()
        compose.onNodeWithTag("holiday_calendar").assertIsOff()
        compose.runOnIdle { assertEquals(1, calls) }
    }

    @Test fun aFailedUpdateCanBeRetriedAtLargeTextSizeWithoutDiscardingExistingNotices() {
        var calls = 0
        val data = HolidayCalendar(year = 2027, receivedYears = listOf(2026, 2027))
        compose.activity.setContent {
            MaterialTheme {
                CompositionLocalProvider(LocalDensity provides Density(LocalDensity.current.density, 2f)) {
                    Column(Modifier.width(282.dp).verticalScroll(rememberScrollState())) {
                        HolidayUpdateControls(Settings(), data, UiText(Language.ZH_TW), {}) {
                            if (++calls == 1) error("fixture")
                        }
                    }
                }
            }
        }
        compose.onNodeWithTag("holiday_refresh").performScrollTo().performClick()
        compose.onNodeWithText("未能更新，稍後可重試。").performScrollTo().assertIsDisplayed()
        compose.onNodeWithTag("holiday_source").assertTextContains("已核對 2026、2027 年公告")
        compose.onNodeWithTag("holiday_refresh").assertIsEnabled().performScrollTo().performClick()
        compose.onNodeWithText("未能更新，稍後可重試。").assertDoesNotExist()
        compose.runOnIdle { assertEquals(2, calls) }
    }
}
