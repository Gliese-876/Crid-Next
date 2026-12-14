package cn.crid.next.core

import java.time.LocalDate
import java.time.LocalTime

/** Validation is shared by local parsers, model-assisted parsing and import transactions. */
object DataValidator {
    const val MAX_COURSES = 500
    const val MAX_LESSONS = 3000
    const val MAX_WEEK_ENTRIES = 366

    fun validateWorkload(courses: List<Course>): List<String> = buildList {
        if (courses.size > MAX_COURSES) add("一次最多处理 $MAX_COURSES 门课程，请拆分课表文件")
        if (courses.sumOf { it.lessons.size.toLong() } > MAX_LESSONS) add("一个方案最多处理 $MAX_LESSONS 项授课安排，请拆分课表文件")
        if (courses.any { course -> course.lessons.any { it.weeks.size > MAX_WEEK_ENTRIES } }) add("单项授课安排最多包含 $MAX_WEEK_ENTRIES 个周次，请检查课表文件")
        if (courses.any { it.name.length > 300 || it.credits.length > 100 || it.extra.size > 100 || it.extra.any { field -> field.key.length > 100 || field.value.length > 8000 } || it.lessons.any { lesson -> lesson.location.length > 1000 || lesson.teacher.length > 1000 || lesson.note.length > 8000 } })
            add("部分课程文字过长，请精简课程名称或附加信息后再导入")
    }

    fun validateSemester(semester: Semester): List<String> = buildList {
        if (semester.id.isBlank()) add("学期标识不能为空")
        if (semester.name.isBlank()) add("请填写学期名称")
        runCatching { SemesterDates.resolve(semester.startDate, semester.endDate, semester.weeks) }
            .exceptionOrNull()?.let { add(it.message ?: "学期日期无效") }
        if (semester.periods.isEmpty()) add("请设置作息时间")
        val periods = semester.periods.sortedBy { it.number }
        if (!periods.areSequential()) add("作息节次编号必须从 1 开始连续且不重复")
        var previousEnd: LocalTime? = null
        periods.forEach { period ->
            val start = parseTime(period.start)
            val end = parseTime(period.end)
            if (start == null || end == null || !start.isBefore(end)) add("第 ${period.number} 节的起止时间无效")
            else {
                if (previousEnd?.isAfter(start) == true) add("第 ${period.number} 节与上一节的时间重叠")
                previousEnd = end
            }
        }
    }.distinct()

    private fun List<Period>.areSequential() = indices.all { this[it].number == it + 1 }

    fun validateCourses(courses: List<Course>, semester: Semester? = null): List<String> {
        val workloadErrors = validateWorkload(courses)
        if (workloadErrors.isNotEmpty()) return workloadErrors
        val sequential = semester?.periods?.areSequential() == true
        return buildList {
            if (courses.isEmpty()) add("没有可导入的课程")
            val first = semester?.startDate?.let(::parseDate)
            val last = semester?.endDate?.let(::parseDate)
            val dates = mutableMapOf<String, LocalDate?>()
            val times = mutableMapOf<String, LocalTime?>()
            fun time(value: String) = times.getOrPut(value) { parseTime(value) }
            val maxWeek = if (semester != null && first != null && last != null && !first.isAfter(last))
                maxOf(ScheduleEngine.weekNumber(semester, last, false) ?: 0, ScheduleEngine.weekNumber(semester, last, true) ?: 0) else null
            courses.forEachIndexed { index, course ->
                val label = course.name.trim().ifBlank { "第 ${index + 1} 门课程" }
                if (course.normalizedName.isBlank()) add("第 ${index + 1} 门课程缺少课程名")
                if (course.lessons.isEmpty()) add("$label：缺少可确定的授课安排")
                course.lessons.forEachIndexed { lessonIndex, lesson ->
                    fun issue(message: String) { add("$label（安排 ${lessonIndex + 1}）：$message") }
                    if (course.isExam && (lesson.unscheduled || lesson.date == null || lesson.weeks.isNotEmpty() ||
                        lesson.startPeriod != null || lesson.endPeriod != null || lesson.startTime == null || lesson.endTime == null)) {
                        issue("考试须指定具体日期和起止时间，不能按周次或节次重复")
                    }
                    if (lesson.unscheduled) {
                        if (lesson.weekday != 0 || lesson.date != null || lesson.startPeriod != null || lesson.endPeriod != null || lesson.startTime != null || lesson.endTime != null)
                            issue("待排课安排不能同时指定星期、日期、节次或时间")
                    } else if (lesson.weekday !in 1..7) issue("星期必须在 1 至 7 之间")
                    if (lesson.date == null && lesson.weeks.isEmpty()) issue("缺少授课周次或具体日期")
                    var nonpositive = false
                    var outside = false
                    for (week in lesson.weeks) {
                        if (week < 1) nonpositive = true
                        if (maxWeek != null && week > maxWeek) outside = true
                    }
                    if (nonpositive) issue("周次必须为正整数")
                    if (outside) issue("授课周次超出目标学期，请调整目标学期或授课安排")
                    lesson.date?.let { value ->
                        val date = dates.getOrPut(value) { parseDate(value) }
                        if (date == null) issue("授课日期无效")
                        else if ((first != null && date.isBefore(first)) || (last != null && date.isAfter(last)))
                            issue("授课日期超出目标学期")
                    }
                    val hasPeriods = lesson.startPeriod != null || lesson.endPeriod != null
                    val hasTimes = lesson.startTime != null || lesson.endTime != null
                    if (!lesson.unscheduled && !hasPeriods && !hasTimes) issue("缺少节次或起止时间")
                    if (hasPeriods) {
                        val start = lesson.startPeriod
                        val end = lesson.endPeriod
                        if (start == null || end == null || start < 1 || end < start) issue("起止节次无效")
                        else if (semester != null) {
                            val missing = if (sequential) end > semester.periods.size
                                else (start..end).any { number -> semester.periods.none { it.number == number } }
                            if (missing) issue("节次无法对应目标学期作息，请先调整作息")
                        }
                    }
                    if (hasTimes) {
                        val start = lesson.startTime?.let(::time)
                        val end = lesson.endTime?.let(::time)
                        if (start == null || end == null || !start.isBefore(end)) issue("起止时间无效")
                        else if (hasPeriods && semester != null) {
                            val periodStart = semester.periods.find { it.number == lesson.startPeriod }?.start?.let(::time)
                            val periodEnd = semester.periods.find { it.number == lesson.endPeriod }?.end?.let(::time)
                            if ((periodStart != null && periodStart != start) || (periodEnd != null && periodEnd != end))
                                issue("指定时间与目标学期节次时间不一致，请确认后保留一种时间表达")
                        }
                    }
                }
            }
        }.distinct()
    }

    internal fun parseTime(value: String): LocalTime? = runCatching { LocalTime.parse(value) }
        .getOrNull()?.takeIf { it.second == 0 && it.nano == 0 }
    internal fun parseDate(value: String): LocalDate? = runCatching { LocalDate.parse(value) }.getOrNull()
}
