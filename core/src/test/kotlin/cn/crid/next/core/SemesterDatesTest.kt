package cn.crid.next.core

import java.time.LocalDate
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertNotNull
import kotlin.test.assertNull
import kotlin.test.assertTrue

class SemesterDatesTest {
    @Test fun `each pair of fields reproduces a full term across year and leap boundaries`() {
        for (sunday in listOf(false, true)) {
            for ((monday, weeks) in listOf("2026-09-07" to 1, "2026-09-07" to 4, "2026-12-28" to 2, "2028-02-28" to 2)) {
                val first = LocalDate.parse(monday).minusDays(if (sunday) 1 else 0)
                val start = first.toString()
                val end = first.plusWeeks(weeks.toLong()).minusDays(1).toString()
                val expected = SemesterDates.Result(start, end, weeks)
                assertEquals(expected, SemesterDates.resolve(start, end, null, sunday))
                assertEquals(expected, SemesterDates.resolve(start, null, weeks, sunday))
                assertEquals(expected, SemesterDates.resolve(null, end, weeks, sunday))
                assertFailsWith<IllegalArgumentException> { SemesterDates.resolve(start, end, weeks + 1, sunday) }
            }
        }
    }

    @Test fun `misaligned seven day intervals cannot become new terms`() {
        for (sunday in listOf(false, true)) {
            val first = LocalDate.parse(if (sunday) "2026-09-06" else "2026-09-07")
            for (offset in 1L..6) {
                val start = first.plusDays(offset)
                val end = start.plusDays(6).toString()
                assertFailsWith<IllegalArgumentException> { SemesterDates.resolve(start.toString(), null, 1, sunday) }
                assertFailsWith<IllegalArgumentException> { SemesterDates.resolve(null, end, 1, sunday) }
                assertFailsWith<IllegalArgumentException> { SemesterDates.resolve(start.toString(), end, 1, sunday) }
            }
        }
    }

    @Test fun `legacy dates stay inclusive until the user explicitly realigns the term`() {
        val start = "2026-09-02"
        for ((end, weeks) in listOf(start to 1, "2026-09-08" to 1, "2026-09-09" to 2)) {
            val expected = SemesterDates.Result(start, end, weeks)
            assertEquals(expected, SemesterDates.resolve(start, end, null))
            assertEquals(expected, SemesterDates.resolve(start, end, weeks))
            assertEquals(expected, SemesterEditor(start, end, weeks).result)
        }

        val monday = SemesterEditor("2026-09-07", "2026-09-20", 2, weekStartsSunday = false)
        val sunday = monday.copy(weekStartsSunday = true)
        assertNull(sunday.result)
        assertEquals(monday.start, sunday.start)
        assertEquals(monday.end, sunday.end)
        assertEquals(monday.weeks, sunday.weeks)
        val corrected = sunday.editStart("2026-09-06").editEnd("2026-09-19")
        assertEquals(SemesterDates.Result("2026-09-06", "2026-09-19", 2), corrected.result)
    }

    @Test fun `editing the same field twice updates priority without reusing stale results`() {
        val oneField = SemesterEditor().editStart("2026-09-02")
        assertNull(oneField.result)
        assertFailsWith<IllegalArgumentException> { SemesterDates.resolve(oneField.start, null, null) }
        val valid = oneField.editWeeks(1)
        assertTrue(valid.errors.isEmpty())
        assertEquals("2026-09-08", valid.result?.endDate)
        assertEquals("2026-09-09", valid.editEnd("2026-09-15").result?.startDate)
        val edited = valid.editStart("2026-09-03").editEnd("2026-09-10")
        assertEquals(SemesterField.WEEKS, edited.derivedField)
        assertEquals(SemesterDates.Result("2026-09-03", "2026-09-10", 2), edited.result)
        for (invalid in listOf(valid.editWeeks(0), valid.editWeeks(-1), valid.editEnd("2026-02-30"),
                edited.editEnd("2026-09-01"))) {
            assertNull(invalid.result)
            assertTrue(invalid.errors.isNotEmpty())
        }
        assertNotNull(valid.result)
    }

    @Test fun `compact labels preserve gaps and deduplicate unsorted weeks`() {
        assertEquals("1–4, 6, 8–10", formatWeekRanges(listOf(1, 2, 3, 4, 6, 8, 9, 10)))
        assertEquals("1, 3, 5", formatWeekRanges(listOf(1, 3, 5)))
        assertEquals("1–3、5", formatWeekRanges(listOf(5, 2, 1, 3, 2), "、"))
        assertEquals("", formatWeekRanges(emptyList()))
        assertEquals("16", formatWeekRanges(listOf(16, 16)))
    }
}
