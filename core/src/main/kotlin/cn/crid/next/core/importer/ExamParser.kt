package cn.crid.next.core.importer

import cn.crid.next.core.Course
import cn.crid.next.core.Lesson
import cn.crid.next.core.ParseResult
import java.text.Normalizer
import java.time.LocalDate
import java.time.LocalTime
import kotlin.math.abs
import kotlin.math.roundToInt

/** A personal exam schedule lists fixed appointments, including seats that vary by sitting. */
internal object ExamParser {
    private val whitespace = Regex("\\s+")
    private val combinedName = Regex("""^[\[［]([^\]］\s]+)[\]］]\s*(.+)$""")
    private val datePattern = Regex("""^(\d{4})\s*[-./年]\s*(\d{1,2})\s*[-./月]\s*(\d{1,2})日?""")
    private val semesterPattern = Regex("""\d{4}\s*[-－–—]\s*\d{4}\s*[学學]年\s*(?:[春夏秋冬]季?|第?[一二三123])[学學]期""")
    private val weekdayPattern = Regex("""(?:\(\s*)?(?:第?\d{1,3}[周週]\s*)?(?:星期|周|週|礼拜|禮拜)([一二三四五六日天1-7])(?:\s*\))?""")
    private val timeRange = Regex("""(\d{1,2}:\d{2})(?::00)?\s*(?:[-~–—至到]|--)\s*(\d{1,2}:\d{2})(?::00)?""")
    private val excel1900 = LocalDate.of(1899, 12, 30)
    private val excel1904 = LocalDate.of(1904, 1, 1)
    private val timingFields = setOf("日期", "时间", "开始时间", "结束时间")
    private val metadata = setOf("考试轮次名称", "类别", "考核方式", "考试方式", "考试类型", "考场号", "上课班号")
    private val pending = setOf("", "-", "--", "待定", "未定", "待安排", "未安排", "暂未安排", "暫未安排")
    private val noData = setOf("暂无数据", "没有数据", "暂无考试安排", "无考试安排", "暫無資料", "暫無考試安排")
    private val headerAliases = mapOf(
        '課' to '课', '試' to '试', '時' to '时', '間' to '间', '場' to '场', '點' to '点', '號' to '号', '學' to '学',
        '類' to '类', '別' to '别', '輪' to '轮', '稱' to '称', '開' to '开', '結' to '结', '碼' to '码',
        '編' to '编', '樓' to '楼', '備' to '备', '註' to '注', '師' to '师', '區' to '区', '幾' to '几',
    )

    private fun normalize(value: String) = Normalizer.normalize(value, Normalizer.Form.NFKC).trim()

    private fun heading(value: String): String {
        val text = normalize(value).replace(whitespace, "").removeSuffix(":")
        return buildString(text.length) { for (ch in text) append(headerAliases[ch] ?: ch) }
    }

    private fun label(key: String): String = when (key) {
        "课程名", "考试课程", "考试课程名称", "科目", "考试科目", "考试科目名称", "课程", "课程名称" -> "课程名称"
        "课程代码及名称", "[课程号]课程名称", "[课程号]课程名", "[课程代码]课程名称", "[课程代码]课程名" -> "课程代码及名称"
        "课程号", "课号", "课程编号", "课程代码" -> "课程代码"
        "考试日期", "日期" -> "日期"
        "考试时间", "考试日期时间", "考试日期及时间", "考试起止时间", "考试时段", "考试时间段", "时间", "时间段" -> "时间"
        "考试开始时间", "开考时间", "开始时间" -> "开始时间"
        "考试结束时间", "结束时间" -> "结束时间"
        "考试星期", "星期", "星期几" -> "星期"
        "考场", "考试地点", "考场地点", "考场名称", "考场教室", "考试教室", "地点", "教室" -> "考场"
        "座号", "座位", "考场座位", "考场座位号", "座位编号", "座位号", "考试座位号" -> "座位号"
        "考试校区", "校区" -> "校区"
        "教学楼", "考试楼", "楼宇" -> "教学楼"
        "任课教师", "授课教师" -> "任课教师"
        "备注", "考试备注" -> "备注"
        in metadata, "学分" -> key
        else -> ""
    }

    fun parse(table: Table, name: String): ParseResult? {
        val examTitle = "考试" in heading(name) || "考试" in heading(table.name) ||
            table.cells.take(15).any { "考试安排" in it.text || "考試安排" in it.text }
        val header = table.rows.entries.firstOrNull { (_, cells) ->
            if (!examTitle && cells.none { "考" in it.text || "座" in it.text }) return@firstOrNull false
            val headings = cells.map { heading(it.text) }
            if (headings.any { "上课时间" in it }) return@firstOrNull false
            val fields = headings.map(::label)
            val named = "课程名称" in fields || "课程代码及名称" in fields
            val appointment = headings.any { "考" in it && label(it) in timingFields }
            val examColumn = "座位号" in fields || headings.any { "考" in it && label(it) in listOf("考场", "课程名称") }
            appointment || (named && (examColumn || (examTitle && fields.any { it in timingFields })))
        } ?: return null
        val columns = header.value.groupBy { label(heading(it.text)) }.filterKeys { it.isNotEmpty() }
        val error = when {
            "课程名称" !in columns && "课程代码及名称" !in columns -> "考试安排中缺少课程名称。"
            columns.values.any { it.size > 1 } -> "考试安排中有重复的表头，请核对各列。"
            else -> null
        }
        if (error != null) return ParseResult(name, emptyList(), errors = listOf(error))
        var sourceSemester = table.cells.asSequence().filter { it.row < header.key }
            .firstNotNullOfOrNull { semesterPattern.find(it.text)?.value } ?: table.sourceSemester
        val courses = mutableListOf<Course>()
        val warnings = mutableListOf<String>()
        val errors = mutableListOf<String>()
        val unresolved = mutableListOf<String>()
        for ((row, cells) in table.rows) {
            if (row <= header.key) continue
            val values = cells.associate { it.column to it.text.trim() }
            fun field(key: String) = columns[key]?.single()?.column?.let(values::get).orEmpty()
            val combined = field("课程代码及名称")
            val sourceName = combined.ifBlank { field("课程名称") }
            if (sourceName in noData || (label(heading(sourceName)) == "课程名称" &&
                    label(heading(field("时间"))) == "时间")) continue
            val identity = combinedName.matchEntire(sourceName)
            val title = identity?.groupValues?.get(2)?.trim() ?: sourceName
            val code = identity?.groupValues?.get(1) ?: field("课程代码")
            val date = field("日期")
            val time = field("时间")
            val start = field("开始时间")
            val end = field("结束时间")
            if (listOf(title, combined, date, time, start, end).all { it.isBlank() }) continue
            if (title.isBlank() || (combined.isNotBlank() && identity == null) ||
                (field("课程代码").isNotBlank() && field("课程代码") != code)) {
                errors += "第 ${row + 1} 行的考试课程名称或代码无法确认。"
                continue
            }
            if (sourceSemester == null) sourceSemester = semesterPattern.find(field("考试轮次名称"))?.value
            if (time in pending && start in pending && end in pending && ':' !in normalize(date)) {
                unresolved += "“$title”的考试时间尚未确定。"
                continue
            }
            val timing = parseTiming(date, time, start, end, field("星期"), table.date1904)
            if (timing == null) {
                errors += "第 ${row + 1} 行的“$title”考试日期或起止时间无法确认，请核对原表。"
                continue
            }
            val room = field("考场")
            if (room.isBlank()) warnings += "“$title”未提供考场，请在考前确认。"
            val location = listOf(field("校区"), field("教学楼"), room).filter(String::isNotBlank).distinct().joinToString(" ")
            val seat = field("座位号")
            val note = listOfNotNull(seat.takeIf { it.isNotBlank() }?.let { "座位号：$it" },
                field("备注").takeIf { it.isNotBlank() }).joinToString("\n")
            val lesson = Lesson(date = timing.date.toString(), weekday = timing.date.dayOfWeek.value,
                startTime = timing.start.toString(), endTime = timing.end.toString(),
                location = location, teacher = field("任课教师"), note = note)
            val extra = buildMap {
                if (code.isNotBlank()) put("课程代码", code)
                for (key in metadata) {
                    val value = field(key)
                    if (value.isNotBlank()) put(key, value)
                }
            }
            courses += Course(name = title, credits = field("学分"), extra = extra, lessons = listOf(lesson), isExam = true)
        }
        return ParseResult(name, courses, warnings.distinct(), errors, sourceSemester, unresolved)
    }

    private data class Timing(val date: LocalDate, val start: LocalTime, val end: LocalTime)

    /** Require one calendar date and one pair of minute-precision clocks, even across separate cells. */
    private fun parseTiming(
        date: String, time: String, start: String, end: String, weekday: String, date1904: Boolean,
    ): Timing? = runCatching {
        val dates = mutableSetOf<LocalDate>()
        val weekdays = mutableSetOf<Int>()
        fun removeDay(text: String) = weekdayPattern.replace(text) { match ->
            val day = match.groupValues[1].replace('天', '日')
            weekdays += day.toIntOrNull() ?: ("一二三四五六日".indexOf(day) + 1)
            " "
        }.trim()
        fun read(source: String, dateOnly: Boolean = false): String {
            val text = removeDay(normalize(source))
            val match = datePattern.find(text)
            if (match != null) {
                val (year, month, day) = match.destructured
                dates += LocalDate.of(year.toInt(), month.toInt(), day.toInt())
                val suffix = text.substring(match.value.length).trim().removePrefix("T")
                return if (dateOnly && (suffix == "00:00:00" || suffix == "00:00")) "" else suffix
            }
            val serial = text.toDoubleOrNull() ?: return text
            require(serial in 0.0..2_958_465.0)
            val days = serial.toLong()
            if (dateOnly || days != 0L) {
                // The 1900 calendar includes a fictitious February 29 at serial 60.
                require(date1904 || days > 60)
                dates += (if (date1904) excel1904 else excel1900).plusDays(days)
            }
            val minutes = (serial - days) * 1440
            val rounded = minutes.roundToInt()
            require(abs(minutes - rounded) < 0.00001)
            if (dateOnly && rounded == 0) return ""
            return LocalTime.of(rounded / 60, rounded % 60).toString()
        }
        if (weekday.isNotBlank()) {
            val text = normalize(weekday)
            require(removeDay(if (text.length == 1) "周$text" else text).isEmpty())
        }
        val clocks = mutableListOf(read(date, dateOnly = true), read(time))
        if (start.isNotBlank() || end.isNotBlank()) clocks += "${read(start)}-${read(end)}"
        val day = dates.single()
        require(weekdays.all { it == day.dayOfWeek.value })
        val range = requireNotNull(timeRange.matchEntire(clocks.single { it.isNotBlank() }))
        val first = LocalTime.parse(range.groupValues[1].padStart(5, '0'))
        val last = LocalTime.parse(range.groupValues[2].padStart(5, '0'))
        require(first.isBefore(last))
        Timing(day, first, last)
    }.getOrNull()
}
