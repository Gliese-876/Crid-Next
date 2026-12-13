package cn.crid.next.ui

import android.annotation.SuppressLint
import android.view.ViewGroup
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import androidx.test.core.app.ActivityScenario
import androidx.test.ext.junit.runners.AndroidJUnit4
import cn.crid.next.MainActivity
import cn.crid.next.core.Lesson
import cn.crid.next.core.ParseResult
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import org.junit.Assert.*
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
class CampusExamImportInstrumentedTest {
    private val header = listOf("序号", "考试轮次名称", "课程", "学分", "类别", "考核方式", "考试时间", "考试地点", "座位号")
        .joinToString("", "<thead><tr>", "</tr></thead>") { "<th>$it</th>" }
    private val round = "2026-2027学年秋季学期期末考试（17-18周）轮次"

    private fun row(course: String, time: String, hidden: Boolean = false) = """
        <tr${if (hidden) " style='display:none'" else ""}>
            <td>1</td><td>$round</td><td><span>$course</span></td>
            <td>3.0</td><td>专业类别</td><td>考试</td><td>$time</td>
            <td>示例楼 示例楼A301</td><td>12</td>
        </tr>
    """.trimIndent()

    private fun report(time: String = "2027-01-04(18周 星期一)10:00-11:40") = """
        <input type="hidden" value="unrelated-fixture-value">
        <div hidden>
            <table id="keywords">$header<tbody>${row("[OLD001]隐藏的旧安排", "2027-01-05 13:00-14:30")}</tbody></table>
        </div>
        <table id="keywords" style="position:sticky;top:0">$header<tbody></tbody></table>
        <table id="keywords">$header<tbody>
            ${row("[OLD002]隐藏行", "2027-01-06 13:00-14:30", hidden = true)}
            ${row("[ABC12345]测试课程Ⅲ", time)}
        </tbody></table>
    """.trimIndent()

    @Test fun nestedReportSkipsStickyHeadersAndHiddenRows() {
        val result = requireNotNull(extract(report()))
        assertTrue(result.valid)
        assertEquals("2026-2027学年秋季学期", result.sourceSemester)
        val exam = result.courses.single()
        assertTrue(exam.isExam)
        assertEquals("测试课程Ⅲ", exam.name)
        assertEquals("3.0", exam.credits)
        assertEquals(mapOf("课程代码" to "ABC12345", "考试轮次名称" to round,
            "类别" to "专业类别", "考核方式" to "考试"), exam.extra)
        assertEquals(Lesson(date = "2027-01-04", weekday = 1, startTime = "10:00", endTime = "11:40",
            location = "示例楼 示例楼A301", note = "座位号：12"), exam.lessons.single())
        assertFalse(result.toString().contains("unrelated-fixture-value"))
    }

    @Test fun pendingExamIsRecognizedWithoutInventingATime() {
        val result = requireNotNull(extract(report("待定")))
        assertFalse(result.valid)
        assertTrue(result.courses.isEmpty())
        assertTrue(result.errors.isEmpty())
        assertTrue(result.unresolved.single().contains("测试课程Ⅲ"))
    }

    @Test fun unrelatedTableWithTheSameIdIsIgnored() {
        assertNull(extract("""
            <table id="keywords"><tr><th>序号</th><th>课程</th><th>上课时间</th></tr>
            <tr><td>1</td><td>测试课程</td><td>每周一</td></tr></table>
        """))
    }

    @Test fun matchingReportOutsideTheCampusOriginIsIgnored() {
        assertNull(extract(report(), origin = "https://outside.example.invalid"))
    }

    /** Intercept every URL, including the main page, so no request reaches a server. */
    @SuppressLint("SetJavaScriptEnabled")
    private fun extract(report: String, origin: String = "https://jwxt.bnuzh.edu.cn"): ParseResult? {
        fun frame(name: String, page: String) = """<iframe id="$name" name="$name" src="/fixture/$page"></iframe>"""
        val portal = "$origin/fixture/portal"
        val pages = mapOf(
            portal to frame("frmDesk", "desk"),
            "$origin/fixture/desk" to frame("frame_1", "exams"),
            "$origin/fixture/exams" to frame("frmReport", "report"),
            "$origin/fixture/report" to "$report<div id='fixture-ready'></div>",
        )
        val ready = CompletableDeferred<Boolean>()
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            lateinit var browser: WebView
            try {
                scenario.onActivity { activity ->
                    browser = WebView(activity)
                    browser.settings.apply {
                        javaScriptEnabled = true
                        allowFileAccess = false
                        allowContentAccess = false
                        cacheMode = WebSettings.LOAD_NO_CACHE
                    }
                    browser.webViewClient = object : WebViewClient() {
                        override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest): WebResourceResponse {
                            val body = pages[request.url.toString()].orEmpty()
                            val html = """<!doctype html><meta charset="UTF-8">
                                <style>html,body,iframe{margin:0;border:0;width:100%;height:100%}</style>
                                <body>$body</body>"""
                            return WebResourceResponse("text/html", "UTF-8", html.byteInputStream())
                        }

                        override fun onPageFinished(view: WebView, url: String?) {
                            if (url == portal) {
                                // A missing frame must fail even tests whose expected result is null.
                                view.evaluateJavascript(
                                    "!!frames.frmDesk.frames.frame_1.frames.frmReport.document.getElementById('fixture-ready')"
                                ) { ready.complete(it == "true") }
                            }
                        }
                    }
                    activity.setContentView(browser)
                    browser.loadUrl(portal)
                }
                return runBlocking {
                    withTimeout(15_000) {
                        assertTrue("All three local frames should be ready", ready.await())
                        withContext(Dispatchers.Main.immediate) { readCampusExams(browser) }
                    }
                }
            } finally {
                scenario.onActivity {
                    (browser.parent as? ViewGroup)?.removeView(browser)
                    browser.destroy()
                }
            }
        }
    }
}
