package cn.crid.next.platform

import cn.crid.next.core.*
import java.time.Instant
import java.time.LocalDate
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import org.junit.Assert.*
import org.junit.Test

class HolidayArchiveTest {
    private val now = Instant.parse("2026-12-12T00:00:00Z")
    private val years = listOf(2026, 2027)
    private fun day(date: String) = LocalDate.parse(date)

    @Test fun noticeForFollowingYearIsCheckedSeparatelyAndAcceptsSingleDayHolidays() {
        val parsed = requireNotNull(HolidaySync.parseNotice(notice2027, 2027))
        assertEquals(HolidayDefaults.calendar(2027).days, parsed.days)
        assertEquals(13, parsed.days.count { it.statutory })
        assertEquals(5, parsed.days.count { it.workday })
        assertNull(HolidaySync.parseNotice(notice2027, 2026))
        assertNull(HolidaySync.parseNotice(notice2027.replace("10号", "9号"), 2027))
        assertNull(HolidaySync.parseNotice(notice2027.replace("9月15日", "9月16日"), 2027))
        assertNull(HolidaySync.parseNotice(notice2027.replace("1月31日", "1月32日"), 2027))
        assertNull(HolidaySync.parseNotice(notice2027.replace("五、端午节", "五、春节"), 2027))
    }

    @Test fun combinedNoticesKeepTheOriginalFestivalAndTheActualNumberOfDays() {
        val notice = """
        国务院办公厅关于2025年部分节假日安排的通知 国办发明电〔2024〕12号
        一、元旦：1月1日放假1天，不调休。
        二、春节：1月28日至2月4日放假调休，共8天。1月26日、2月8日上班。
        三、清明节：4月4日至6日放假，共3天。
        四、劳动节：5月1日至5日放假调休，共5天。4月27日上班。
        五、端午节：5月31日至6月2日放假，共3天。
        六、国庆节、中秋节：10月1日至8日放假调休，共8天。9月28日、10月11日上班。
        国务院办公厅 2024年11月12日
        """.trimIndent()
        val parsed = requireNotNull(HolidaySync.parseNotice(notice, 2025))
        assertEquals(33, parsed.days.size)
        assertEquals(13, parsed.days.count { it.statutory })
        assertEquals("中秋节", parsed.days.single { it.date == "2025-10-06" }.name)
        assertTrue(parsed.days.single { it.date == "2025-10-08" }.extraRest)
        assertNull(HolidaySync.parseNotice(notice.replace("共8天", "共7天"), 2025))
    }

    @Test fun theLocatorCannotSupplyDatesOrSendRequestsToAnUnrelatedHost() {
        val url = HolidayDefaults.SOURCE_2027
        val listing = """<a href="$url" target="_blank">国务院办公厅关于2027年部分节假日安排的通知</a>"""
        assertEquals(listOf(url), HolidaySync.governmentListing(listing, 2027))
        assertTrue(HolidaySync.governmentListing(listing, 2028).isEmpty())
        assertTrue(HolidaySync.governmentListing(listing.replace("gov.cn", "gov.cn.example"), 2027).isEmpty())
        val index = """{"year":2027,"papers":["http://www.gov.cn/x","$url?next=1","$url","$url","https://www.gov.cn.example/test"]}"""
        assertEquals(listOf(url), HolidaySync.officialPapers(index, 2027))
        assertTrue(HolidaySync.officialPapers(index, 2026).isEmpty())
        assertTrue(HolidaySync.officialPapers("{}", 2027).isEmpty())
    }

    @Test fun automaticCheckSkipsFreshYearsAndFetchesBothSidesOfAnAutumnTerm() {
        val recent = HolidayArchive(checkedAt = now.toEpochMilli(), requested = years, received = years)
        assertEquals(years, HolidayArchive.targetYears(day("2026-09-01")))
        assertEquals(listOf(2027), HolidayArchive.targetYears(day("2027-01-01")))
        assertFalse(recent.due(years, now.plusSeconds(86_399)))
        assertTrue(recent.due(years, now.plusSeconds(86_400)))
        assertTrue(recent.due(years, now.minusSeconds(1)))
        assertTrue(recent.copy(checkedOffline = true).due(years, now, online = true))
        assertFalse(recent.copy(checkedOffline = true).due(years, now, online = false))
        assertTrue(recent.due(listOf(2027), now))
        assertTrue(recent.copy(received = listOf(2026)).due(years, now.plusSeconds(21_600)))
    }

    @Test fun onlineYearsNeverReadCalendarAndAnUnavailableProviderPreservesValidOfflineResults() = runBlocking {
        val archive = HolidayArchive().refresh(years, now, { HolidayDefaults.calendar(it) }, { error("unexpected access") })
        assertEquals(years, archive.received)
        val cached = archive.effective(true)
        assertTrue(cached.days.any { it.date == "2026-10-01" })
        assertTrue(cached.days.any { it.date == "2027-02-08" })
        val checked = mutableListOf<Int>()
        val mixed = archive.refresh(years, now, { HolidayDefaults.calendar(it).takeIf { it.year == 2027 } }) { year ->
            checked += year
            listOf(HolidayDay("2026-10-10", "调休", workday = true, teachingDate = "2026-10-06"),
                HolidayDay("2026-10-01", "调休", workday = true),
                HolidayDay("2026-10-20", "调休", extraRest = true))
        }
        assertEquals(listOf(2026), checked)
        val visible = mixed.effective(true)
        assertEquals(1, visible.calendarDates.size)
        assertTrue(visible.days.single { it.date == "2026-10-01" }.statutory)
        assertTrue(visible.days.none { it.date == "2026-10-20" })
        assertEquals("2026-10-06", visible.days.single { it.date == "2026-10-10" }.teachingDate)
        assertEquals(cached.days, mixed.effective(false).days)
        assertEquals(visible.days, mixed.refresh(years, now, { null }, { null }).effective(true).days)
        assertTrue(mixed.refresh(years, now, { null }, null).inferred.isEmpty())
        assertTrue(mixed.refresh(years, now, { HolidayDefaults.calendar(it) }, { error("unexpected") }).inferred.isEmpty())
        assertEquals(mixed, Json.decodeFromString<HolidayArchive>(Json.encodeToString(mixed)))
    }

    @Test fun calendarRecognizesOnlyCompleteHolidayMarkersAndRejectsAmbiguousMakeupDays() {
        val results = HolidayInference(2026)
        fun event(value: String, date: String, count: Long = 1L, name: String = "") {
            results.add(value, day(date), day(date).plusDays(count), name)
        }
        event("春節（放假）", "2026-02-15", 9)
        event("【班】国庆节", "2026-10-10")
        event("补10月6日（星期二）的课", "2026-10-10")
        event("补10月6日（星期二）的课", "2026-10-10")
        event("补10月7日（星期二）的课", "2026-10-10")
        event("国庆节聚餐", "2026-10-03")
        event("申请调休", "2026-10-12")
        event("休", "2026-10-20")
        event("班", "2026-01-04", name = "中国大陆节假日")
        event("放假", "2026-05-03", name = "我的个人日历")
        event("清明节放假", "2026-04-05", 22)
        event("劳动节补班", "2026-05-09")
        event("劳动节假期", "2026-05-09")
        event("按2026年10月5日课表上课", "2026-09-20")
        event("补2026年10月6日的课", "2026-09-20")
        val days = results.days()
        assertEquals(11, days.size)
        assertEquals(4, days.count { it.statutory })
        assertEquals(5, days.count { it.extraRest })
        assertTrue(days.first().workday)
        assertEquals("2026-10-06", days.last().teachingDate)
        assertFalse(Json.encodeToString(days).contains("星期二"))
    }

    @Test fun offlineDatesChangeActualClassesButNotAnExamOrOtherYears() = runBlocking {
        val inference = HolidayInference(2028)
        inference.add("国庆节假期", day("2028-10-01"), day("2028-10-08"))
        inference.add("补10月4日的课", day("2028-10-08"), day("2028-10-09"))
        val archive = HolidayArchive().refresh(listOf(2028), now, { null }, { inference.days() })
        val term = Semester("s", "Term", "2028-10-02", "2028-10-15", 2, emptyList())
        val plan = Plan("p", "s", "Plan", listOf(
            Course(name = "A", lessons = listOf(Lesson(listOf(1), 3, startTime = "08:00", endTime = "09:00"))),
            Course(name = "A", isExam = true, lessons = listOf(Lesson(date = "2028-10-04", startTime = "08:00", endTime = "09:00")))))
        val schedule = ScheduleEngine.prepare(term, plan, Settings(makeupMode = MakeupMode.ON), archive.effective(true))
        val actual = schedule.actualDaysFrom(day(term.startDate)).toList()
        assertTrue(actual.first().single().course.isExam)
        assertEquals(day("2028-10-08"), actual.last().single().date)
        assertTrue(OccurrenceStatus.MAKEUP in actual.last().single().statuses)
        val state = AppState(listOf(term), listOf(plan), term.id, plan.id,
            Settings(remindersEnabled = true, makeupMode = MakeupMode.ON))
        val zone = java.time.ZoneId.of("Asia/Shanghai")
        val reminders = ReminderSnapshot.create(state, archive.effective(true), now, zone).notices
        assertEquals(listOf("2028-10-04T08:00", "2028-10-08T08:00"), reminders.map { it.startLocal })
        assertTrue(reminders.first().isExam && !reminders.first().isMakeup)
        assertTrue(reminders.last().isMakeup && !reminders.last().isExam)
        val restored = ReminderSnapshot.create(state, archive.effective(false), now, zone).notices
        assertTrue(restored.none { it.isMakeup })
        assertEquals(2, restored.count { it.startLocal == "2028-10-04T08:00" })
        assertEquals(0, archive.effective(false).calendarDates.size)
        assertEquals(8, archive.effective(true).calendarDates.size)
        assertTrue(archive.effective(true).days.any { it.date.startsWith("2026") })
    }

    private val notice2027 = """
        国务院办公厅关于2027年部分节假日安排的通知 国办发明电〔2026〕10号
        一、元旦：1月1日至3日放假，共3天。
        二、春节：2月5日至13日放假调休，共9天。1月31日、2月14日上班。
        三、清明节：4月3日至5日放假，共3天。
        四、劳动节：5月1日至5日放假调休，共5天。5月8日上班。
        五、端午节：6月9日放假，共1天。
        六、中秋节：9月15日放假，共1天。
        七、国庆节：10月1日至7日放假调休，共7天。9月26日、10月9日上班。
        国务院办公厅 2026年11月5日
    """.trimIndent()
}
