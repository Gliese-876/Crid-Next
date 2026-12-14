package cn.crid.next.data

import cn.crid.next.core.importer.TimetableParser
import java.io.File
import java.net.URLEncoder
import java.nio.charset.Charset
import org.junit.Assert.*
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class CampusDownloadFilenameTest {
    @get:Rule val temporary = TemporaryFolder()
    private val url = "https://jwxt.bnuzh.edu.cn/frame/excel?method=download"
    private val page = "https://jwxt.bnuzh.edu.cn/student/timetable"
    private val request = CampusDownloadRequest(url, page, "FilenameTest")
    private val actualGarbled = "����ʦ����ѧ�麣У��2026-2027ѧ���＾ѧ��ѧ���α�"
    private val actualTitle = "北京师范大学珠海校区2026-2027学年秋季学期学生课表"
    private val fixtures = sequenceOf(File(".."), File(".")).map { File(it, "tests/测试用例") }.first(File::isDirectory)

    @Test fun reportedLossyNameUsesTheOfficialExportTitleForBothDownloadPathsAndImportName() {
        val bytes = File(fixtures, "$actualTitle.xls").readBytes()
        for (capture in listOf(false, true)) {
            val file = transfer(bytes, "attachment; filename=\"$actualGarbled.xls\"", capture,
                target = "$url&title=${encodeTwice("$actualTitle.xls")}")
            assertEquals("$actualTitle.xls", file.name)
            assertArrayEquals(bytes, file.readBytes())
            val preview = TimetableParser.parse(file.readBytes(), file.name)
            assertEquals(actualTitle, preview.name)
            assertEquals(11, preview.courses.size)
            assertTrue(preview.errors.isEmpty())
        }
    }

    @Test fun bothDownloadPathsPreferTrustedMetadataAndNeverGuessFromTheBody() {
        val bytes = File(fixtures, "$actualTitle.xls").readBytes()
        val lossy = "attachment; filename=\"$actualGarbled.xls\""
        val listener = "attachment; filename*=UTF-8''%E8%AF%BE%E8%A1%A8.xls"
        val titled = "$url&title=${encodeTwice("链接课表.xls")}"
        for (capture in listOf(false, true)) {
            assertEquals("timetable.xls", transfer(bytes, null, capture).name)
            assertEquals("timetable.xls", transfer(byteArrayOf(1), lossy, capture).name)
            for (damaged in listOf(lossy, "attachment", "attachment; filename=\"\uFFFD.xls\"")) {
                assertEquals("课表.xls", transfer(bytes, damaged, capture, listener).name)
            }
            assertEquals("课表.xls", transfer(bytes, lossy, capture,
                target = "https://jwxt.bnuzh.edu.cn/files/%E8%AF%BE%E8%A1%A8.xls").name)
            assertEquals("响应课表.xls", transfer(bytes, "attachment; filename=响应课表.xls",
                capture, listener, titled).name)
            for (expected in listOf("课程 C++ & 100% %20.xls", "Schedule.xls", "export.xls")) {
                val target = "$url&title=${encodeTwice(expected)}&fileSavePath=opaque"
                assertEquals(expected, transfer(bytes, lossy, capture, target = target).name)
            }
        }
    }

    @Test fun repeatedFriendlyNamesNeverOverwritePriorDownloadsOrLeavePartialFiles() {
        val one = transfer(byteArrayOf(1, 2), "attachment; filename=课表.xls", capture = false)
        val two = transfer(byteArrayOf(3, 4), "attachment; filename=课表.xls", capture = true)
        assertEquals(one.name, two.name)
        assertNotEquals(one.canonicalPath, two.canonicalPath)
        assertArrayEquals(byteArrayOf(1, 2), one.readBytes())
        assertArrayEquals(byteArrayOf(3, 4), two.readBytes())
        assertTrue(one.canonicalPath.startsWith(temporary.root.canonicalPath + File.separator))
        assertFalse(temporary.root.walk().any { it.name == ".download.part" })
    }

    @Test fun malformedAmbiguousAndUnrelatedQueryTitlesAreNeverUsed() {
        val title = encodeTwice("不应使用.xls")
        val targets = listOf(
            "$url&title=$title&title=$title",
            "$url&title=%25FF.xls",
            "$url&title=${encodeTwice("\uFFFD.xls")}",
            "https://jwxt.bnuzh.edu.cn/other?method=download&title=$title",
            "https://jwxt.bnuzh.edu.cn/frame/excel?method=other&title=$title",
        )
        for (target in targets) {
            val file = transfer(byteArrayOf(1), null, capture = false, target = target)
            assertEquals("timetable.xls", file.name)
        }
    }

    private fun encodeTwice(value: String): String {
        fun encode(input: String) = URLEncoder.encode(input, "UTF-8").replace("+", "%20")
        return encode(encode(value))
    }

    private fun transfer(bytes: ByteArray, disposition: String?, capture: Boolean,
        listenerHeader: String? = null, target: String = url): File {
        var connections = 0
        val downloader = CampusDownload(temporary.root, { responseUrl ->
            connections++
            val headers = mutableMapOf("Content-Type" to "application/vnd.ms-excel",
                "Content-Length" to bytes.size.toString())
            if (disposition != null) headers["Content-Disposition"] = disposition
            CampusResponse(responseUrl, body = bytes, headers = headers)
        })
        val input = request.copy(url = target, contentDisposition = listenerHeader)
        val result = if (capture) (downloader.intercept(input, CampusDownloadCancellation()) as CampusTransfer.Downloaded).file
            else downloader.download(input)
        assertEquals(1, connections)
        return result
    }

    private fun name(header: String?, path: String = "/fallback.xls", mime: String? = null) =
        CampusDownload.safeFilename(header, path, mime)
    private fun escaped(value: String, charset: Charset = Charsets.UTF_8) =
        value.toByteArray(charset).joinToString("") { "%%%02X".format(it.toInt() and 0xFF) }

    @Test fun extendedUtf8UsesItsLanguageAndWinsInEitherOrder() {
        val expected = "学生选课课程表.xls"
        val encoded = escaped(expected)
        listOf("attachment; filename=fallback.xls; filename*=UTF-8'zh-CN'$encoded",
            "attachment; FILENAME*=utf-8''$encoded; filename=fallback.xls").forEach { assertEquals(expected, name(it)) }
    }

    @Test fun legacyNamesRoundTripInPathsHeadersAndEncodedFormValues() {
        for (charset in listOf("UTF-8", "GBK", "GB2312", "GB18030")) {
            val expected = if (charset == "GB18030") "课表𠀀.xls" else "校园课表-春季学期.xls"
            val encoded = escaped(expected, Charset.forName(charset))
            assertEquals(charset, expected, name("attachment; filename*=$charset'zh'$encoded"))
            assertEquals(charset, expected, name("attachment; filename=\"$encoded\""))
            assertEquals(charset, expected, name(null, "/download/$encoded"))
            val formName = "春季课表 A+B.xls"
            assertEquals(formName, name("attachment; filename=${URLEncoder.encode(formName, charset)}"))
        }
        assertEquals("café.xls", name("attachment; filename*=ISO-8859-1'fr'caf%E9.xls"))
        for ((expected, charset) in mapOf("学生选课课程表.xls" to "ISO-8859-1", "课表😀.xls" to "windows-1252")) {
            val misread = String(expected.toByteArray(), Charset.forName(charset))
            assertEquals(expected, name("attachment; filename=\"$misread\""))
        }
    }

    @Test fun invalidExtendedEncodingFallsBackWithoutReplacementCharacters() {
        listOf("UTF-8''%C0%AF.xls", "UTF-8''%ED%A0%80.xls", "UTF-8''%E8%AF.xls", "UTF-8''%GG.xls",
            "UTF-8''%", "UTF-8''", "UTF-8''%20", "UTF-8''%EF%BF%BD.xls", "Unknown''%E8%AF%BE.xls",
            "UTF-8'bad language'%E8%AF%BE.xls", "GBK''%81.xls", "bad-value", "UTF-8''literal space.xls").forEach {
            assertEquals(it, "正常课程.xls", name("attachment; filename*=$it; filename=正常课程.xls"))
        }
    }

    @Test fun urlAndExtendedNamesNeverTreatPlusAsFormSpaceOrDecodeTwice() {
        assertEquals("A+B.xls", name("attachment; filename=A+B.xls"))
        assertEquals("A+B.xls", name("attachment; filename=A%2BB.xls"))
        assertEquals("Spring term.xls", name("attachment; filename=Spring%20term.xls"))
        val encoded = "${escaped("课表")}+A%2BB.xls"
        assertEquals("课表+A+B.xls", name(null, "/$encoded"))
        assertEquals("课表+A+B.xls", name("attachment; filename*=UTF-8''$encoded"))
        assertEquals("课表%20A.xls", name("attachment; filename*=UTF-8''${escaped("课表")}%2520A.xls"))
        assertEquals("A%20B.xls", name("attachment; filename=A%2520B.xls"))
    }

    @Test fun healthyUnicodeAndLatinNamesAreNotGuessedAsChineseBytes() {
        listOf("学生选课课程表.xls", "Résumé été.xls", "Müller.xls", "Ångström.xls", "A+B.xls", "课表😀.xls",
            "中文 English 2026.xls", "100% complete.xls", "rate%Q1.xls", "café.xls", "ÖÐÎÄ.xls").forEach {
            assertEquals(it, name("attachment; filename=\"$it\""))
        }
    }

    @Test fun lossyOrMalformedNamesFallBackWithoutGuessingMissingBytes() {
        assertEquals("fallback.xls", name("attachment; filename=\"课\uFFFD表.xls\""))
        assertEquals("fallback.xls", name("attachment; filename*=UTF-8''%FF.xls"))
        assertEquals("fallback.xls", name("attachment; filename=\"\uD800.xls\""))
        assertEquals("timetable.csv", name(null, "/", "text/csv"))
    }

    @Test fun quotedParametersPreserveSemicolonsAndUnescapeQuotes() {
        assertEquals("课表;春季.xls", name("attachment; filename=\"课表;春季.xls\"; size=42"))
        assertEquals("课表_春季_.xls", name("attachment; filename=\"课表\\\"春季\\\".xls\""))
        assertEquals("课表.xls", name("attachment; filename=\"C:\\download\\课表.xls\""))
        assertEquals("课表.xls", name("attachment; filename=\"C:\\\\download\\\\课表.xls\""))
    }

    @Test fun badOrDuplicateParametersDoNotHideValidFallbacks() {
        assertEquals("正常.xls", name("attachment; filename*=\"unterminated; filename=正常.xls"))
        assertEquals("正常.xls", name("attachment; filename*=UTF-8''one.xls; filename*=UTF-8''two.xls; filename=正常.xls"))
        assertEquals("fallback.xls", name("attachment; filename=one.xls; filename=two.xls"))
        assertEquals("fallback.xls", name("attachment; filename=\"\""))
        assertEquals("正常.xls", name("attachment; filename*=\"UTF-8''bad.xls\"junk; filename=正常.xls"))
    }

    @Test fun decodedPathSeparatorsAndControlsCannotEscapeDestination() {
        assertEquals("课表.xls", name("attachment; filename=\"../../课表.xls\""))
        assertEquals("a_b.xls", name("attachment; filename=\"a\nb.xls\""))
        assertEquals("课表.xls", name("attachment; filename*=UTF-8''..%2F..%2F${escaped("课表.xls")}"))
        assertEquals("课表.xls", name("attachment; filename=%2E%2E%5C${escaped("课表.xls")}"))
        assertEquals("a_b_c_.xls", name("attachment; filename*=UTF-8''a%00b%0Ac%E2%80%AE.xls"))
        assertEquals("timetable.xls", name("attachment; filename=..", mime = "application/vnd.ms-excel"))
        assertEquals("_CON.xls", name("attachment; filename=CON.xls"))
        assertFalse(name("attachment; filename=\".download.part\"").startsWith('.'))
    }

    @Test fun byteLimitKeepsExtensionAndNeverCutsSurrogatePairs() {
        for (longName in listOf("课".repeat(160) + ".xlsx", "😀".repeat(160) + ".xls", "a".repeat(400) + ".CSV")) {
            val result = name("attachment; filename=\"$longName\"")
            assertTrue(result.toByteArray(Charsets.UTF_8).size <= 240)
            assertTrue(result.endsWith(longName.substring(longName.lastIndexOf('.'))))
            assertEquals(result, String(result.toByteArray(Charsets.UTF_8), Charsets.UTF_8))
            assertFalse(result.contains('\uFFFD'))
        }
    }

    @Test fun mimeTypeControlsSuffixBeforeByteTruncation() {
        assertEquals("课表.xls", name("attachment; filename=课表.exe", mime = " Application/Vnd.Ms-Excel; charset=UTF-8"))
        val result = name("attachment; filename=${"课".repeat(160)}.wrong", mime = "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
        assertTrue(result.endsWith(".xlsx"))
        assertTrue(result.toByteArray(Charsets.UTF_8).size <= 240)
    }
}
