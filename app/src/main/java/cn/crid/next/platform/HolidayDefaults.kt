package cn.crid.next.platform

import cn.crid.next.core.HolidayCalendar
import cn.crid.next.core.HolidayDay
import java.time.LocalDate

/** Reviewed notices remain usable without connectivity or calendar access. */
object HolidayDefaults {
    const val SOURCE = "https://www.gov.cn/zhengce/zhengceku/202511/content_7047091.htm"
    const val SOURCE_2027 = "https://www.gov.cn/zhengce/zhengceku/202611/content_7085102.htm"

    internal val names = listOf("元旦", "春节", "清明节", "劳动节", "端午节", "中秋节", "国庆节")

    // Lunar New Year's Eve, Qingming, Dragon Boat and Mid-Autumn in the Gregorian calendar.
    // https://www.hko.gov.hk/tc/gts/time/conversion1_text.htm
    // State Council Order 795 defines the statutory subset. These anchors alone never predict a break or a workday.
    private val festivals = mapOf(
        2025 to "01-28 04-04 05-31 10-06",
        2026 to "02-16 04-05 06-19 09-25",
        2027 to "02-05 04-05 06-09 09-15",
        2028 to "01-25 04-04 05-28 10-03",
        2029 to "02-12 04-04 06-16 09-22",
        2030 to "02-02 04-05 06-05 09-12",
        2031 to "01-22 04-05 06-24 10-01",
        2032 to "02-10 04-04 06-12 09-19",
        2033 to "01-30 04-04 06-01 09-08",
        2034 to "02-18 04-05 06-20 09-27",
        2035 to "02-07 04-05 06-10 09-16",
        2036 to "01-27 04-04 05-30 10-04",
    )

    internal fun statutory(year: Int): Map<String, Set<LocalDate>> {
        val dates = festivals[year]?.split(" ") ?: return emptyMap()
        fun day(value: String) = LocalDate.parse("$year-$value")
        val eve = day(dates[0])
        return mapOf(
            "元旦" to setOf(day("01-01")),
            "春节" to (0L..3L).mapTo(mutableSetOf(), eve::plusDays),
            "清明节" to setOf(day(dates[1])),
            "劳动节" to setOf(day("05-01"), day("05-02")),
            "端午节" to setOf(day(dates[2])),
            "中秋节" to setOf(day(dates[3])),
            "国庆节" to setOf(day("10-01"), day("10-02"), day("10-03")),
        )
    }

    internal val bundled by lazy { listOf(calendar(2026), calendar(2027)) }

    fun calendar(year: Int = 2026): HolidayCalendar {
        val statutory = statutory(year)
        val days = mutableListOf<HolidayDay>()
        fun add(name: String, start: String, count: Int, vararg workdays: String) {
            val first = LocalDate.parse("$year-$start")
            repeat(count) { offset ->
                val date = first.plusDays(offset.toLong())
                val legal = date in statutory.getValue(name)
                days += HolidayDay(date.toString(), name, statutory = legal, extraRest = !legal)
            }
            workdays.forEach { days += HolidayDay("$year-$it", name, workday = true) }
        }
        when (year) {
            2026 -> {
                add("元旦", "01-01", 3, "01-04")
                add("春节", "02-15", 9, "02-14", "02-28")
                add("清明节", "04-04", 3)
                add("劳动节", "05-01", 5, "05-09")
                add("端午节", "06-19", 3)
                add("中秋节", "09-25", 3)
                add("国庆节", "10-01", 7, "09-20", "10-10")
            }
            2027 -> {
                add("元旦", "01-01", 3)
                add("春节", "02-05", 9, "01-31", "02-14")
                add("清明节", "04-03", 3)
                add("劳动节", "05-01", 5, "05-08")
                add("端午节", "06-09", 1)
                add("中秋节", "09-15", 1)
                add("国庆节", "10-01", 7, "09-26", "10-09")
            }
            else -> return HolidayCalendar(year = year)
        }
        return HolidayCalendar(year, days.sortedBy { it.date }, source = if (year == 2026) SOURCE else SOURCE_2027)
    }
}
