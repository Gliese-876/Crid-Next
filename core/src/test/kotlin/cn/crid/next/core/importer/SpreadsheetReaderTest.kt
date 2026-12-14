package cn.crid.next.core.importer

import org.junit.Test
import java.io.ByteArrayOutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith

class SpreadsheetReaderTest {
    @Test fun `html preserves plain line breaks and blank fields in explicit course records`() {
        val rows = """<tr><td>物理<BR> 李老师 <br/><br> A203 </td>
            <td><div class="xkinfo"><div>数学<br><br>B101</div></div></td></tr>"""
        val cells = SpreadsheetReader.read("<table>$rows</table>".toByteArray()).single().cells
        assertEquals("物理\n李老师\nA203", cells[0].text)
        assertEquals("数学\nB101", cells[1].text)
        assertEquals(listOf("数学\n\nB101"), cells[1].blocks)
    }

    @Test fun `html skips occupied columns until each rowspan ends`() {
        val rows = """<tr><th rowspan="3">节次</th><th colspan="2" rowspan="2">周一</th><th>周二</th></tr>
            <tr><td>物理</td></tr><tr><td colspan="2">数学</td></tr><tr><td>第三节</td></tr>"""
        val table = SpreadsheetReader.read("<table>$rows</table>".toByteArray()).single()
        assertEquals(listOf(TableCell(1, 3, "物理"), TableCell(2, 1, "数学", 2), TableCell(3, 0, "第三节")),
            table.cells.drop(3))
    }

    @Test fun `html bounds spans before adding offsets and counts covered positions`() {
        fun rejection(rows: String) = assertFailsWith<IllegalArgumentException> {
            SpreadsheetReader.read("<table>$rows</table>".toByteArray())
        }.message
        assertEquals("表格跨度过大。", rejection("""<tr><td>A</td><td colspan="2147483647">B</td></tr>"""))
        assertEquals("表格跨度过大。", rejection("""<tr><td>A</td></tr><tr><td rowspan="2147483648">B</td></tr>"""))
        assertEquals("表格范围过大。", rejection("""<tr><td colspan="100" rowspan="2001">A</td></tr>"""))
    }

    @Test fun `xlsx retains shared and inline strings while ignoring unrelated XML`() {
        val bytes = workbook {
            entry("xl/styles.xml", "unused XML".toByteArray())
            entry("xl/sharedStrings.xml", "<sst><si><r><t>共享</t></r><r><t>文本</t></r></si></sst>".toByteArray())
            entry("xl/worksheets/sheet1.xml", """<worksheet><sheetData><row>
                <c r="A1" t="s"><v>0</v></c><c r="B1" t="inlineStr"><is><t>内联文本</t></is></c>
                </row></sheetData></worksheet>""".toByteArray())
            entry("xl/worksheets/_rels/sheet1.xml.rels", "unused relationships".toByteArray())
        }
        val table = SpreadsheetReader.read(bytes).single()
        assertEquals(listOf(TableCell(0, 0, "共享文本"), TableCell(0, 1, "内联文本")), table.cells)
        assertEquals(mapOf(0 to table.cells), table.rows)
    }

    @Test fun `xlsx resolves late shared strings and preserves text split over multiple reads`() {
        val longText = "教室".repeat(5000)
        val bytes = workbook {
            entry("xl/worksheets/sheet1.xml", """<worksheet><sheetData><row>
                <c r="A1" t="s"><v>0</v></c><c r="B1"><v>2.5</v></c>
                <c r="C1" t="inlineStr"><is><r><t>$longText</t></r><r><t>&amp;B</t></r></is></c>
                </row></sheetData></worksheet>""".toByteArray())
            entry("xl/worksheets/sheet2.xml", """<x:worksheet xmlns:x="urn:test"><x:sheetData><x:row>
                <x:c r="AA2" t="s"><x:v>1</x:v></x:c>
                </x:row></x:sheetData></x:worksheet>""".toByteArray())
            entry("xl/sharedStrings.xml", "<sst><si><t> </t></si><si><t>数学</t></si></sst>".toByteArray())
        }
        val sheets = SpreadsheetReader.read(bytes)
        assertEquals(listOf(TableCell(0, 1, "2.5"), TableCell(0, 2, "$longText&B")), sheets[0].cells)
        assertEquals(listOf(TableCell(1, 26, "数学")), sheets[1].cells)
    }

    @Test fun `xlsx rejects declarations in shared strings and invalid references`() {
        val sheet = """<worksheet><sheetData><row><c r="A1" t="s"><v>1</v></c></row></sheetData></worksheet>"""
        fun rejection(xml: String) = assertFailsWith<IllegalArgumentException> {
            SpreadsheetReader.read(workbook {
                entry("xl/worksheets/sheet1.xml", sheet.toByteArray())
                entry("xl/sharedStrings.xml", xml.toByteArray())
            })
        }.message
        assertEquals("文件包含不支持的 XML 声明。", rejection("""<!DOCTYPE sst [<!ENTITY a "A">]><sst><si><t>&a;</t></si></sst>"""))
        assertEquals("工作簿文字索引损坏。", rejection("<sst><si><t>数学</t></si></sst>"))
    }

    @Test fun `ignored zip entries still count toward the decompressed size limit`() {
        val bytes = workbook {
            putNextEntry(ZipEntry("xl/styles.xml"))
            val block = ByteArray(8192)
            repeat(64 * 1024 * 1024 / block.size) { write(block) }
            closeEntry()
        }
        val error = assertFailsWith<IllegalArgumentException> { SpreadsheetReader.read(bytes) }
        assertEquals("文件解压后过大。", error.message)
    }

    private fun workbook(contents: ZipOutputStream.() -> Unit): ByteArray = ByteArrayOutputStream().also { out ->
        ZipOutputStream(out).use { zip ->
            zip.entry("xl/workbook.xml", "<workbook/>".toByteArray())
            zip.contents()
        }
    }.toByteArray()

    private fun ZipOutputStream.entry(name: String, bytes: ByteArray) {
        putNextEntry(ZipEntry(name))
        write(bytes)
        closeEntry()
    }
}
