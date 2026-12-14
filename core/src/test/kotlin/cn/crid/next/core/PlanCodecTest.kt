package cn.crid.next.core

import cn.crid.next.core.importer.TimetableParser
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import java.io.File
import java.time.LocalDate
import org.junit.Assert.*
import org.junit.Test

class PlanCodecTest {
    private val course = Course(name = "高等数学", credits = "4", color = CourseColors.colorFor("高等数学"), extra = mapOf("考核" to "考试"), lessons = listOf(Lesson(weeks = listOf(1, 3, 5), weekday = 3, startPeriod = 1, endPeriod = 2, teacher = "陈老师", location = "主楼 101", note = "携带教材")))
    private val plan = Plan(semesterId = "private-semester-id", name = "我的课表", courses = listOf(course))

    @Test fun `published files can be merged backed up and restored into an 18 week term`() {
        val folder = sequenceOf(File("../examples"), File("examples")).first(File::isDirectory)
        fun open(name: String) = TimetableParser.parse(File(folder, name).readBytes(), name)
        val term = Semester("fall", "2026 秋季", "2026-09-07", "2027-01-10", 18, listOf(
            Period(1, "08:00", "08:45"), Period(2, "08:55", "09:40"),
            Period(3, "10:00", "10:45"), Period(4, "10:55", "11:40")))
        val input = open("timetable.json")
        val preview = ImportEngine.preview(input, term, null, ImportMode.NEW)
        assertTrue(preview.errors.toString(), preview.valid)
        assertEquals(0, preview.duplicates)
        assertEquals(0, preview.conflicts)
        assertTrue(preview.warnings.any { "专题研讨（示例）" in it && "尚未确定" in it })
        val initial = AppState(semesters = listOf(term), settings = Settings(showOutOfWeek = false, holidaysEnabled = false))
        val original = ImportEngine.apply(initial, input, term.id, null, ImportMode.NEW, input.name)
        val exams = open("exams.html")
        fun append(state: AppState) = ImportEngine.apply(state, exams, term.id, state.selectedPlanId, ImportMode.MERGE, input.name)
        val merged = append(original)
        assertEquals(merged, append(merged))
        val backup = PlanCodec.encode(merged.plan!!)
        val restored = ImportEngine.apply(initial, PlanCodec.decode(backup), term.id, null, ImportMode.NEW, input.name)
        val saved = restored.plan!!
        assertEquals(original.plan!!.courses, merged.plan!!.courses.filterNot { it.isExam })
        assertEquals(5, saved.courses.map { it.id }.filter { it.isNotBlank() }.distinct().size)
        assertEquals(merged.plan!!.courses.map { it.copy(id = "") }, saved.courses.map { it.copy(id = "") })
        val pending = saved.courses.flatMap { it.lessons }.single { it.unscheduled }
        assertEquals(listOf(5, 9, 13), pending.weeks)
        assertNull(ScheduleEngine.lessonTimes(term, pending))

        val schedule = ScheduleEngine.prepare(term, saved, restored.settings, HolidayCalendar())
        val actual = schedule.actualDaysFrom(LocalDate.parse(term.startDate)).flatten().toList()
        val finals = actual.filter { it.course.isExam }
        assertEquals(listOf("2027-01-04", "2027-01-06"), finals.map { it.date.toString() })
        assertEquals(listOf("座位号：007", "座位号：016"), finals.map { it.lesson.note })
        val classes = actual.filterNot { it.course.isExam }
        assertEquals(30, classes.size)
        val venues = classes.groupBy { it.lesson.location }
        assertEquals((1..16).toList(), venues.getValue("示例教学楼 A101").map { it.week })
        assertEquals((2..16 step 2).toList(), venues.getValue("示例教学楼 B203").map { it.week })
        val labs = venues.getValue("示例实验室 C305")
        assertEquals(listOf(2, 4, 6, 10, 12, 14), labs.map { it.week })
        assertTrue(labs.all { it.lesson.note == "自备电脑" && it.durationMinutes == 90L })
        assertTrue(classes.filter { it.course.name == "数学与建模（示例）" }.all { it.durationMinutes == 100L })
    }

    @Test fun normalizedTitlesAreRecomputedAfterAnEditAndNotSavedWithTheCourse() {
        val original = course.copy(name = "  Ｍath  ")
        val encoded = Json.encodeToString(Course.serializer(), original)
        assertEquals("math", original.identityKey())
        assertEquals("calculus", original.copy(name = "Calculus").identityKey())
        assertEquals("EXAM:math", original.copy(isExam = true).identityKey())
        assertEquals(encoded, Json.encodeToString(Course.serializer(), original))
        assertFalse(encoded.contains("normalizedName"))
        assertEquals("math", Json.decodeFromString(Course.serializer(), encoded).identityKey())
        assertTrue(DataValidator.validateCourses(listOf(original.copy(isExam = true, name = "　")))
            .any { it.contains("缺少课程名") })
    }

    @Test fun `older settings retain their defaults without relaxing unknown field checks`() {
        val expected = Settings(theme = ThemeMode.DARK, language = Language.EN)
        for (extra in listOf("", ",\"hdrControls\":true", ",\"hdrControls\":false")) {
            val restored = Json.decodeFromString<Settings>("""{"theme":"DARK","language":"EN"$extra}""")
            assertEquals(expected, restored)
            assertFalse(Json.encodeToString(Settings.serializer(), restored).contains("hdrControls"))
        }
        assertThrows(SerializationException::class.java) {
            Json.decodeFromString<AppState>("""{"unknownTimetableField":true}""")
        }
        assertThrows(SerializationException::class.java) {
            Json.decodeFromString<Course>("""{"name":"Math","lessons":[],"unknownCourseField":true}""")
        }
    }

    @Test fun `version one decodes older courses without optional flags or assigned colors`() {
        val old = PlanCodec.encode(plan.copy(courses = listOf(course.copy(color = 0))))
            .replace(Regex(",\\s*\"unscheduled\": false"), "")
        assertFalse(old.contains("unscheduled"))
        assertFalse(old.contains("isExam"))
        val decoded = PlanCodec.decode(old)
        assertEquals(plan.name, decoded.name)
        assertEquals(course.copy(color = 0), decoded.courses.single())
        assertFalse(PlanCodec.decode(old.replaceFirst("\"lessons\"", "\"isExam\": true, \"lessons\"")).valid)
    }

    @Test fun `export omits semester settings and private metadata`() {
        val sensitive = mapOf("API_Key" to "example-sensitive-value", "PASSWORD" to "example-password-value")
        val protected = plan.copy(courses = listOf(course.copy(extra = course.extra + sensitive)))
        val text = PlanCodec.encode(protected)
        assertTrue(text.contains("\"version\": 1"))
        assertTrue(text.contains("\"format\": \"crid-next\""))
        assertFalse(text.contains("private-semester-id"))
        assertFalse(text.contains("semesterId"))
        assertFalse(text.contains("settings"))
        for (value in sensitive.values) assertFalse(value in text)
        assertEquals(plan.courses, PlanCodec.decode(text).courses)
    }

    @Test fun `corrupt or incompatible backups are rejected without echoing private input`() {
        val text = PlanCodec.encode(plan)
        val invalid = listOf(
            text.replace("\"version\": 1", "\"version\": 2"),
            text.replace("\"version\": 1", "\"version\": \"1\""),
            text.replace("\"version\": 1,", ""),
            text.replace("crid-next", "another-format"),
            text.replace("\"weekday\": 3", "\"weekday\": 9"),
            text.replaceFirst("{", "{\"apiKey\":\"example-private-input\","),
            text.replace("考核", "authorization"),
            text.take(text.length / 2), "[]",
        )
        for ((index, input) in invalid.withIndex()) {
            val result = PlanCodec.decode(input)
            assertFalse("Unexpectedly read invalid backup $index", result.valid)
            assertTrue(result.errors.isNotEmpty())
            assertFalse(result.errors.joinToString().contains("example-private-input"))
        }
    }

    @Test fun `deeply nested corrupt files fail before exhausting the decoder stack`() {
        val text = "{\"format\":\"crid-next\",\"version\":1,\"courses\":" + "[".repeat(2000) + "0" + "]".repeat(2000) + "}"
        assertFalse(PlanCodec.decode(text).valid)
        val named = plan.copy(name = "括号 [ { 与引号 \\\" 均可出现在名称中")
        assertEquals(named.name, PlanCodec.decode(PlanCodec.encode(named)).name)
    }
}
