package cn.crid.next

import androidx.test.ext.junit.runners.AndroidJUnit4
import cn.crid.next.core.Lesson
import cn.crid.next.core.importer.TimetableParser
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import java.io.ByteArrayOutputStream
import java.util.zip.ZipEntry
import java.util.zip.ZipOutputStream

@RunWith(AndroidJUnit4::class)
class TimetableParserXlsxInstrumentedTest {
    @Test fun androidXmlReaderCombinesInlineAndSharedStringsInArchiveOrder() {
        val parsed = TimetableParser.parse(workbook(), "schedule.xlsx")
        assertTrue(parsed.errors.toString(), parsed.valid)
        val course = parsed.courses.single()
        assertEquals("数据结构", course.name)
        assertEquals(listOf(Lesson(listOf(1, 2, 3), 3, 2, 3, location = "科学楼203", teacher = "张老师")), course.lessons)
    }

    @Test fun androidXmlReaderRejectsDocumentTypeDeclarationsBeforeResolvingStrings() {
        val bytes = workbook("""<!DOCTYPE sst [<!ENTITY a "A">]>""")
        val parsed = TimetableParser.parse(bytes, "schedule.xlsx")
        assertFalse(parsed.valid)
        assertTrue(parsed.courses.isEmpty())
        assertTrue(parsed.errors.isNotEmpty())
    }

    @Test fun androidXmlReaderKeepsTheExamDateRoomAndSeat() {
        val parsed = TimetableParser.parse(workbook(exam = true), "考试安排.xlsx")
        assertTrue(parsed.errors.toString(), parsed.valid)
        val exam = parsed.courses.single()
        assertTrue(exam.isExam)
        assertEquals("数据结构", exam.name)
        assertEquals(Lesson(date = "2026-12-21", weekday = 1, startTime = "08:30", endTime = "10:30",
            location = "科学楼203", note = "座位号：03"), exam.lessons.single())
    }

    private fun workbook(declaration: String = "", exam: Boolean = false): ByteArray {
        val ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
        val bytes = ByteArrayOutputStream()
        ZipOutputStream(bytes).use { zip ->
            fun entry(name: String, xml: String) {
                zip.putNextEntry(ZipEntry("xl/$name"))
                zip.write(xml.toByteArray())
                zip.closeEntry()
            }
            entry("workbook.xml", """<workbook xmlns="$ns"/>""")
            val schedule = if (exam) "2026-12-21 08:30-10:30" else "1-3周 三[2-3] 科学楼203"
            val timingLabel = if (exam) "考试时间" else "上课时间地点"
            val detailLabel = if (exam) "考试地点" else "任课教师"
            val detail = if (exam) "科学楼203" else "张老师"
            val seatHeader = if (exam) """<c r="D1" t="inlineStr"><is><t>座位号</t></is></c>""" else ""
            val seat = if (exam) """<c r="D2" t="inlineStr"><is><t>03</t></is></c>""" else ""
            entry("worksheets/sheet1.xml", """
                <worksheet xmlns="$ns"><sheetData>
                  <row><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c><c r="C1" t="s"><v>2</v></c>$seatHeader</row>
                  <row><c r="A2" t="s"><v>3</v></c><c r="B2" t="inlineStr"><is><t>$schedule</t></is></c>
                       <c r="C2" t="inlineStr"><is><t>$detail</t></is></c>$seat</row>
                </sheetData></worksheet>""")
            entry("sharedStrings.xml", """
                $declaration<sst xmlns="$ns"><si><t>课程名称</t></si><si><t>$timingLabel</t></si><si><t>$detailLabel</t></si>
                <si><r><t>数据</t></r><r><t>结构</t></r></si></sst>""")
        }
        return bytes.toByteArray()
    }
}
