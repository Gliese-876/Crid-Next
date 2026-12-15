package cn.crid.next.ui

import android.net.Uri
import android.webkit.WebView
import androidx.activity.compose.setContent
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.test.*
import androidx.compose.ui.test.junit4.createAndroidComposeRule
import androidx.test.espresso.Espresso.onView
import androidx.test.espresso.action.ViewActions
import androidx.test.espresso.matcher.ViewMatchers.isAssignableFrom
import cn.crid.next.MainActivity
import cn.crid.next.core.Language
import cn.crid.next.data.AppRepository
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import kotlin.math.abs

class ModalToolbarInstrumentedTest {
    @get:Rule val compose = createAndroidComposeRule<MainActivity>()
    private val text = UiText(Language.EN)

    private class Host {
        var color by mutableStateOf(Color.Red)
        var open by mutableStateOf(true)
        var closes = 0
        fun close() { closes++; open = false }
    }

    private fun install(dialog: @Composable (Host) -> Unit): Host {
        val host = Host()
        compose.runOnUiThread {
            compose.activity.setContent {
                MaterialTheme(colorScheme = cridColorScheme(false)) {
                    Box(Modifier.fillMaxSize().background(host.color))
                    if (host.open) dialog(host)
                }
            }
        }
        compose.waitForIdle()
        return host
    }

    @Test fun importCloseIsOpaqueAndHasOneAccessibleAction() {
        val repo = AppRepository.get(compose.activity)
        val host = install {
            val state by repo.state.collectAsState()
            ImportDialog(repo, state, text, null, {}, it::close, {})
        }
        fun close() = compose.onNodeWithContentDescription("Close import")
        fun pixels() = close().captureToImage().toPixelMap()
        val plain = pixels()
        compose.runOnIdle { host.color = Color.Blue }
        val changedHost = pixels()
        var leaked = 0
        for (y in 0 until plain.height) for (x in 0 until plain.width) {
            val a = plain[x,y]
            val b = changedHost[x,y]
            if (abs(a.red - b.red) + abs(a.blue - b.blue) > .04f) leaked++
        }
        assertTrue(leaked < plain.width * plain.height * .01f)
        compose.onAllNodesWithContentDescription("Close import").assertCountEquals(1)
        val bounds = close().fetchSemanticsNode().boundsInRoot
        assertTrue(minOf(bounds.width, bounds.height) >= 47.5f * compose.density.density)
        close().performClick()
        compose.waitUntil(4_000) { !host.open }
        compose.runOnIdle { assertEquals(1, host.closes) }
    }

    @Test fun historyActionsPreserveNativeWebViewTouchesScrollBackForwardAndReload() {
        fun page(title: String) = "data:text/html;charset=utf-8," + Uri.encode("""
            <!doctype html><html><head>
            <meta name="viewport" content="width=device-width,initial-scale=1">
            <title>$title</title></head><body style="margin:0;min-height:3200px">
            <main style="height:3200px">$title</main>
            <script>document.addEventListener('click',function(){document.title='Touched'});</script>
            </body></html>
        """.trimIndent())
        val first = page("First")
        val second = page("Second")
        val host = install { CampusBrowser(first, text, {}, it::close) }
        lateinit var web: WebView
        onView(isAssignableFrom(WebView::class.java)).check { view, missing ->
            if (missing != null) throw missing
            web = view as WebView
        }
        fun title(expected: String) = compose.waitUntil(10_000) { compose.runOnUiThread { web.title == expected } }
        fun back() = compose.onNodeWithContentDescription("Go back")
        fun forward() = compose.onNodeWithContentDescription("Go forward")
        title("First")
        back().assertIsNotEnabled()
        forward().assertIsNotEnabled()
        val content = onView(isAssignableFrom(WebView::class.java))
        content.perform(ViewActions.click())
        title("Touched")
        content.perform(ViewActions.swipeUp())
        compose.waitUntil(5_000) { compose.runOnUiThread { web.scrollY > 0 } }

        // Loading a second offline document builds a real WebBackForwardList on the
        // production view, without consulting a portal or substituting its WebViewClient.
        compose.runOnUiThread { web.loadUrl(second) }
        title("Second")
        back().assertIsEnabled().performClick()
        compose.waitUntil(5_000) { compose.runOnUiThread { web.url == first } }
        forward().assertIsEnabled().performClick()
        title("Second")
        content.perform(ViewActions.click())
        title("Touched")
        compose.onNodeWithContentDescription("Reload page").performClick()
        title("Second")
        compose.onNodeWithTag("campus_close").performClick()
        compose.waitUntil(4_000) { !host.open }
        compose.runOnIdle { assertEquals(1, host.closes) }
    }

    @Test fun nestedAboutBackButtonReturnsToTheSameVisibleLicenseRow() {
        val host = install { AboutDialog(text, onDismiss = it::close) }
        compose.onNodeWithTag("about_content").performScrollToNode(hasTestTag("about_license"))
        val entry = compose.onNodeWithTag("about_license")
        val before = entry.fetchSemanticsNode().boundsInRoot
        entry.performClick()
        compose.onNodeWithTag("about_document_back").assertIsDisplayed().performClick()
        compose.onNodeWithTag("about_document_back").assertDoesNotExist()
        assertEquals(before, entry.fetchSemanticsNode().boundsInRoot)
        compose.onNodeWithTag("about_back").performClick()
        compose.waitUntil(4_000) { !host.open }
        compose.runOnIdle { assertEquals(1, host.closes) }
    }
}
