package cn.crid.next.core.importer

import cn.crid.next.core.Lesson
import cn.crid.next.core.ParseResult
import jxl.Workbook
import jxl.write.DateTime
import jxl.write.Label
import org.junit.Test
import java.io.ByteArrayOutputStream
import java.time.Instant
import java.util.Date
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream
import kotlin.test.assertEquals
import kotlin.test.assertFalse
import kotlin.test.assertNull
import kotlin.test.assertTrue

class ExamParserTest {
    private fun html(vararg rows: List<String>): ByteArray = rows.joinToString("", "<table>", "</table>") { cells ->
        cells.joinToString("", "<tr>", "</tr>") { "<td>$it</td>" }
    }.toByteArray()

    private fun parse(vararg rows: List<String>): ParseResult = TimetableParser.parse(html(*rows), "考试安排.xls")

    private val zhuhai = listOf("序号", "考试轮次名称", "课程", "学分", "类别", "考核方式", "考试时间", "考试地点", "座位号")
    private val round = "2026-2027学年秋季学期期末考试（17-18周）轮次"

    @Test fun `traditional headers preserve the original course and room spelling in portal text`() {
        val result = TimetableParser.parseExamText(
            "課程名稱\t學分\t考試日期\t考試時間\t考試地點\t座位號\t類別\n" +
                "語言學Ⅲ\t3\t2027-1-4 (第18週 星期一)\t09:00-11:00\t教學樓201\t05\t專業課"
        )
        assertTrue(result.valid, result.errors.toString())
        val exam = result.courses.single()
        assertEquals("語言學Ⅲ", exam.name)
        assertEquals("3", exam.credits)
        assertEquals("專業課", exam.extra["类别"])
        assertEquals(Lesson(date = "2027-01-04", weekday = 1, startTime = "09:00", endTime = "11:00",
            location = "教學樓201", note = "座位号：05"), exam.lessons.single())
    }

    @Test fun `Zhuhai exam rows preserve a combined course code and dated sitting with week annotation`() {
        val result = parse(zhuhai, zhuhai, listOf("1", round, "[ABC12345]测试课程Ⅲ", "3.0", "专业类别", "考试",
            "2027-01-04(18周 星期一)10:00-11:40", "示例楼 示例楼A301", "12"))
        assertTrue(result.valid, result.errors.toString())
        assertEquals("2026-2027学年秋季学期", result.sourceSemester)
        val exam = result.courses.single()
        assertTrue(exam.isExam)
        assertEquals("测试课程Ⅲ", exam.name)
        assertEquals("3.0", exam.credits)
        assertEquals(mapOf("课程代码" to "ABC12345", "考试轮次名称" to round, "类别" to "专业类别", "考核方式" to "考试"), exam.extra)
        assertEquals(Lesson(date = "2027-01-04", weekday = 1, startTime = "10:00", endTime = "11:40",
            location = "示例楼 示例楼A301", note = "座位号：12"), exam.lessons.single())
    }

    @Test fun `pending exams remain unresolved while empty rows and portal placeholders are ignored`() {
        val result = parse(zhuhai, listOf("暂无数据"), List(9) { "" },
            listOf("1", round, "数学", "2", "", "考试", "待定", "", ""),
            listOf("2", round, "化学", "2", "", "考试", "", "", ""))
        assertTrue(result.courses.isEmpty())
        assertEquals(2, result.unresolved.size)
        assertFalse(result.valid)
    }

    @Test fun `html exam exports preserve room and seat without retaining student identity`() {
        val result = parse(
            listOf("2026-2027学年秋季学期"),
            listOf("学号", "姓名", "[课程号]课程名", "考试时间", "考试地点", "座位号", "考试方式", "备注"),
            listOf("123456", "测试同学", "[CS1]数据结构", "2026年12月21日（周一）<br>８：３０～１０：３０",
                "教学楼201", "03", "闭卷", "携带证件")
        )
        assertTrue(result.valid, result.errors.toString())
        assertEquals("2026-2027学年秋季学期", result.sourceSemester)
        val exam = result.courses.single()
        assertTrue(exam.isExam)
        assertEquals("数据结构", exam.name)
        assertEquals(mapOf("课程代码" to "CS1", "考试方式" to "闭卷"), exam.extra)
        assertEquals(Lesson(date = "2026-12-21", weekday = 1, startTime = "08:30", endTime = "10:30",
            location = "教学楼201", note = "座位号：03\n携带证件"), exam.lessons.single())
        assertFalse("测试同学" in result.toString() || "123456" in result.toString())
    }

    @Test fun `date and time fields can be split across columns without a room`() {
        val result = parse(listOf("课程名称", "课程代码", "考试日期", "星期", "考试时段"),
            listOf("数学", "MA", "2026/12/22", "二", "13:30:00 至 15:30:00"))
        assertTrue(result.valid, result.errors.toString())
        assertTrue(result.warnings.any { it.contains("考场") })
        assertEquals(Lesson(date = "2026-12-22", weekday = 2, startTime = "13:30", endTime = "15:30"),
            result.courses.single().lessons.single())
    }

    @Test fun `binary xls timestamps are interpreted as spreadsheet clocks independent of the device zone`() {
        val output = ByteArrayOutputStream()
        val workbook = Workbook.createWorkbook(output)
        try {
            val sheet = workbook.createSheet("考试安排", 0)
            listOf("课程名称", "考试开始时间", "考试结束时间").forEachIndexed { index, label ->
                sheet.addCell(Label(index, 0, label))
            }
            sheet.addCell(Label(0, 1, "数学"))
            sheet.addCell(DateTime(1, 1, Date.from(Instant.parse("2026-12-21T08:00:00Z")), DateTime.GMT))
            sheet.addCell(DateTime(2, 1, Date.from(Instant.parse("2026-12-21T10:30:00Z")), DateTime.GMT))
            workbook.write()
        } finally {
            workbook.close()
        }
        val result = TimetableParser.parse(output.toByteArray(), "考试安排.xls")
        assertTrue(result.valid, result.errors.toString())
        assertEquals(Lesson(date = "2026-12-21", weekday = 1, startTime = "08:00", endTime = "10:30"),
            result.courses.single().lessons.single())
    }

    @Test fun `xlsx numeric dates and fractional hours use the declared Excel calendar`() {
        for ((workbook, serial) in listOf("<workbook/>" to 46377, """<workbook><workbookPr date1904="1"/></workbook>""" to 44915)) {
            val result = parseNumericSheet(workbook, serial)
            assertTrue(result.valid, result.errors.toString())
            assertEquals(Lesson(date = "2026-12-21", weekday = 1, startTime = "08:00", endTime = "10:30"),
                result.courses.single().lessons.single())
        }
    }

    private fun parseNumericSheet(workbook: String, serial: Int): ParseResult {
        val sheet = """<worksheet><sheetData>
            <row><c r="A1" t="inlineStr"><is><t>课程名称</t></is></c>
            <c r="B1" t="inlineStr"><is><t>考试日期</t></is></c>
            <c r="C1" t="inlineStr"><is><t>开始时间</t></is></c>
            <c r="D1" t="inlineStr"><is><t>结束时间</t></is></c></row>
            <row><c r="A2" t="inlineStr"><is><t>数学</t></is></c>
            <c r="B2"><v>$serial</v></c><c r="C2"><v>0.3333333333333333</v></c><c r="D2"><v>0.4375</v></c></row>
            </sheetData></worksheet>"""
        val bytes = ByteArrayOutputStream().also { out ->
            ZipOutputStream(out).use { zip ->
                mapOf("xl/worksheets/sheet1.xml" to sheet, "xl/workbook.xml" to workbook).forEach { (name, xml) ->
                    zip.putNextEntry(ZipEntry(name))
                    zip.write(xml.toByteArray())
                    zip.closeEntry()
                }
            }
        }.toByteArray()
        return TimetableParser.parse(bytes, "考试安排.xlsx")
    }

    @Test fun `invalid or ambiguous sittings cannot be silently dropped or assigned a default date`() {
        val header = listOf("考试科目", "考试时间")
        for (value in listOf("09:00-11:00", "2026-02-29 9:00-11:00", "2026-12-21 周日 09:00-11:00",
            "2026-12-21 11:00-09:00", "2026-12-21 9:00-10:00 14:00-15:00", "2026-12-21 9:00:05-11:00:05")) {
            val result = parse(header, listOf("数学", "2026-12-22 14:00-16:00"), listOf("化学", value))
            assertFalse(result.valid, value)
            assertTrue(result.errors.any { "第 3 行" in it }, result.errors.toString())
        }
    }

    @Test fun `a course assessed by exam remains a weekly class`() {
        val bytes = html(listOf("课程名称", "考核方式", "上课时间地点"), listOf("数学", "考试", "1-8周 一[1-2] 教学楼A"))
        assertNull(ExamParser.parse(SpreadsheetReader.read(bytes).single(), "课表"))
        val result = TimetableParser.parse(bytes, "课表.xls")
        assertTrue(result.valid, result.errors.toString())
        assertFalse(result.courses.single().isExam)
    }
}
