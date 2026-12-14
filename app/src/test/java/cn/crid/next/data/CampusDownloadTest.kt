package cn.crid.next.data

import java.io.File
import java.io.IOException
import java.net.URL
import kotlinx.coroutines.CancellationException
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class CampusDownloadTest {
    @get:Rule val temporary = TemporaryFolder()
    private val page = "https://jwxt.bnuzh.edu.cn/student/schedule?semester=1"
    private val first = "https://jwxt.bnuzh.edu.cn/export"
    private fun request(url: String = first) = CampusDownloadRequest(url, page, "CampusTest/1.0")
    private fun cache() = File(temporary.root, "browser-downloads")

    @Test fun legacyNavigationUpgradesOnlyTrustedHostsAndPreservesTheEncodedService() {
        for (portal in listOf(CampusPortals.BEIJING, CampusPortals.ZHUHAI)) {
            assertEquals(portal, CampusPortals.secureNavigationUrl(portal))
        }
        val suffix = "/cas/login?service=https%3A%2F%2Fss.bnu.edu.cn%2Fwww%3FredirectUrl%3D%252F#form"
        assertEquals("https://cas.bnu.edu.cn$suffix", CampusPortals.secureNavigationUrl("http://cas.bnu.edu.cn:80$suffix"))
        listOf("http://bnu.edu.cn.evil.example/file", "http://evilbnu.edu.cn/", "http://user@cas.bnu.edu.cn/",
            "http://cas.bnu.edu.cn:8080/", "file:///tmp/course.xls", "javascript:alert(1)").forEach {
            assertNull(CampusPortals.secureNavigationUrl(it))
        }
    }

    @Test fun campusDomainsAcceptCasHopsAndRejectLookalikes() {
        listOf("https://bnu.edu.cn/", "https://zyfw.prsc.bnu.edu.cn/cas/login.action", "https://jwxt.bnuzh.edu.cn/caslogin",
            "https://cas.bnu.edu.cn/login", "https://jwxt.bnuzh.edu.cn:443/export").forEach { assertTrue(it, CampusDownload.isCampusUrl(it)) }
        listOf("http://jwxt.bnuzh.edu.cn/", "https://bnuzh.edu.cn.attacker.test/", "https://fakebnuzh.edu.cn/",
            "https://jwxt.bnuzh.edu.cn:8443/", "https://user@jwxt.bnuzh.edu.cn/", "file:///timetable.xls", "blob:https://jwxt.bnuzh.edu.cn/id",
            "data:text/plain,test", "https://localhost/", "https://127.0.0.1/", "javascript:alert(1)").forEach {
            assertFalse(it, CampusDownload.isCampusUrl(it))
        }
    }

    @Test fun downloadedBytesAndReadableFilenameArePreserved() {
        val response = CampusResponse(URL(first), body = "timetable bytes".toByteArray(), headers = mapOf(
            "Content-Disposition" to "attachment; filename*=UTF-8''%E8%AF%BE%E8%A1%A8.xls",
            "Content-Type" to "application/vnd.ms-excel"))
        val fractions = mutableListOf<Pair<Long, Long>>()
        val file = CampusDownload(cache(), { response }).download(request(), onProgress = { bytes, total -> fractions += bytes to total })
        assertEquals("课表.xls", file.name)
        assertEquals("timetable bytes", file.readText())
        assertEquals(file.length(), fractions.last().first)
        assertTrue(file.canonicalPath.startsWith(cache().canonicalPath + File.separator))
        assertFalse(cache().walk().any { it.name.endsWith(".part") })
        assertTrue(response.disconnected)
    }

    @Test fun eachRedirectUsesItsOwnCookiesAndSafeReferrer() {
        val second = "https://zyfw.prsc.bnu.edu.cn/timetable.xls"
        val responses = listOf(
            CampusResponse(URL(first), 302, headers = mapOf("Location" to second)),
            CampusResponse(URL(second), body = byteArrayOf(1, 2, 3)),
        )
        val requested = mutableListOf<String>()
        val cookies = mapOf(first to "zhuhai=one", second to "beijing=two")
        val downloader = CampusDownload(cache(), { url -> responses.single { it.url.toExternalForm() == url.toExternalForm() } }, cookiesFor = { url -> requested += url; cookies[url] })
        downloader.download(request())
        assertEquals(listOf(first, second), requested)
        assertEquals("zhuhai=one", responses[0].getRequestProperty("Cookie"))
        assertEquals("beijing=two", responses[1].getRequestProperty("Cookie"))
        assertEquals(page, responses[0].getRequestProperty("Referer"))
        assertEquals("https://jwxt.bnuzh.edu.cn/", responses[1].getRequestProperty("Referer"))
        assertEquals("CampusTest/1.0", responses[1].getRequestProperty("User-Agent"))
        assertNull(responses[1].getRequestProperty("Authorization"))
        assertFalse(responses[0].instanceFollowRedirects)
    }

    @Test fun redirectsApplyResponseCookiesBeforeFollowingSameOrigin() {
        val second = "https://jwxt.bnuzh.edu.cn/download/timetable.xls"
        val responses = listOf(
            CampusResponse(URL(first), 303, headers = mapOf("Location" to "/download/timetable.xls", "Set-Cookie" to "session=renewed")),
            CampusResponse(URL(second), body = byteArrayOf(7)),
        )
        var currentCookie = "session=old"
        val received = mutableListOf<Pair<String, String>>()
        CampusDownload(cache(), { url -> responses.single { it.url.toExternalForm() == url.toExternalForm() } }, { currentCookie }, { url, cookie ->
            received += url to cookie; currentCookie = cookie
        }).download(request())
        assertEquals(listOf(first to "session=renewed"), received)
        assertEquals("session=renewed", responses[1].getRequestProperty("Cookie"))
    }

    @Test fun unrelatedHostRedirectIsRejectedBeforeAnyRequest() {
        val visited = mutableListOf<URL>()
        val failure = assertThrows(CampusDownloadException::class.java) {
            CampusDownload(cache(), { url -> visited += url; CampusResponse(url, 302, headers = mapOf("Location" to "https://example.org/steal")) })
                .download(request())
        }
        assertEquals(CampusDownloadFailure.UNSUPPORTED_LINK, failure.reason)
        assertEquals(1, visited.size)
        assertFalse(cache().exists())
    }

    @Test fun legacyHttpRedirectIsUpgradedWithoutAnyCleartextRequest() {
        val visited = mutableListOf<String>()
        val file = CampusDownload(cache(), { url ->
            visited += url.toExternalForm()
            if (visited.size == 1) CampusResponse(url, 302, headers = mapOf("Location" to "http://jwxt.bnuzh.edu.cn/plain"))
            else CampusResponse(url, body = byteArrayOf(1))
        }).download(request())
        assertEquals(listOf(first, "https://jwxt.bnuzh.edu.cn/plain"), visited)
        assertEquals(1L, file.length())
        val direct = assertThrows(CampusDownloadException::class.java) {
            CampusDownload(cache(), { throw AssertionError("Direct HTTP must never connect") }).download(request("http://jwxt.bnuzh.edu.cn/plain"))
        }
        assertEquals(CampusDownloadFailure.UNSUPPORTED_LINK, direct.reason)
    }

    @Test fun redirectsCannotCycleOrRunForever() {
        var requests = 0
        assertThrows(CampusDownloadException::class.java) {
            CampusDownload(cache(), { url -> requests++; CampusResponse(url, 302, headers = mapOf("Location" to first)) }).download(request())
        }
        assertEquals(1, requests)
        requests = 0
        assertThrows(CampusDownloadException::class.java) {
            CampusDownload(cache(), { url -> requests++; CampusResponse(url, 302, headers = mapOf("Location" to "/hop$requests")) }).download(request())
        }
        assertEquals(9, requests)
    }

    @Test fun unauthorizedAndPartialResponsesNeverBecomeFiles() {
        for (status in listOf(401, 403, 404, 500, 206)) {
            assertThrows(CampusDownloadException::class.java) {
                CampusDownload(cache(), { CampusResponse(it, status, body = "private error".toByteArray()) }).download(request())
            }
            assertFalse(cache().exists())
        }
    }

    @Test fun sizeLimitAppliesBeforeConnectingAfterHeadersAndDuringStreaming() {
        val limit = CampusDownload.MAX_BYTES
        assertThrows(CampusDownloadException::class.java) {
            CampusDownload(cache(), { error("Oversized transfer must not start") })
                .download(request().copy(contentLength = limit + 1))
        }
        val tooLarge = assertThrows(CampusDownloadException::class.java) {
            CampusDownload(cache(), { CampusResponse(it, headers = mapOf("Content-Length" to (limit + 1).toString())) })
                .download(request())
        }
        assertEquals(CampusDownloadFailure.TOO_LARGE, tooLarge.reason)
        assertFalse(cache().exists())
        val file = CampusDownload(cache(), { CampusResponse(it, body = ByteArray(limit.toInt())) }).download(request())
        assertEquals(limit, file.length())
    }

    @Test fun incompleteOrOversizedBodiesNeverLeaveAnImportableFile() {
        val responses = listOf(
            CampusResponse(URL(first)) to CampusDownloadFailure.EMPTY,
            CampusResponse(URL(first), body = byteArrayOf(1), headers = mapOf("Content-Length" to "100")) to
                CampusDownloadFailure.CONNECTION,
            CampusResponse(URL(first), body = ByteArray(CampusDownload.MAX_BYTES.toInt() + 1)) to
                CampusDownloadFailure.TOO_LARGE,
        )
        for ((response, reason) in responses) {
            val failure = assertThrows(CampusDownloadException::class.java) {
                CampusDownload(cache(), { response }).download(request())
            }
            assertEquals(reason, failure.reason)
            assertTrue(response.disconnected)
            assertTrue(cache().listFiles()!!.isEmpty())
        }
    }

    @Test fun cancellationDisconnectsAndRemovesPartialBytes() {
        val signal = CampusDownloadCancellation()
        val response = CampusResponse(URL(first), body = ByteArray(50_000))
        assertThrows(CancellationException::class.java) {
            CampusDownload(cache(), { response }).download(request(), signal) { bytes, _ -> if (bytes > 0) signal.cancel() }
        }
        assertTrue(response.disconnected)
        assertEquals(0, cache().listFiles()!!.size)
    }

    @Test fun cancelledBeforeStartAvoidsNetworkAndDisk() {
        val signal = CampusDownloadCancellation().apply { cancel() }
        assertThrows(CancellationException::class.java) {
            CampusDownload(cache(), { throw AssertionError("Should not connect") }).download(request(), signal)
        }
        assertFalse(cache().exists())
    }

    @Test fun connectionFailureDoesNotExposeUrlOrErrorBody() {
        val failure = assertThrows(CampusDownloadException::class.java) {
            CampusDownload(cache(), { throw IOException("https://jwxt.bnuzh.edu.cn/?token=private") }).download(request())
        }
        assertEquals("CONNECTION", failure.message)
        assertNull(failure.cause)
    }

    @Test fun injectedHeaderNewlinesAreOmitted() {
        val response = CampusResponse(URL(first), body = byteArrayOf(1))
        CampusDownload(cache(), { response }, { "session=a\r\nInjected:b" }).download(request().copy(userAgent = "agent\nInjected:b"))
        assertNull(response.getRequestProperty("Cookie"))
        assertNull(response.getRequestProperty("User-Agent"))
    }
}
