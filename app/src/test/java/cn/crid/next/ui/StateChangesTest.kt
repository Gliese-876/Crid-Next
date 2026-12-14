package cn.crid.next.ui

import cn.crid.next.core.*
import java.util.Locale
import org.junit.Assert.*
import org.junit.Test

class StateChangesTest {
    private val term = Semester("term", "Autumn", "2026-09-07", "2027-01-10", 18,
        listOf(Period(1, "08:00", "08:45")))
    private val plan = Plan(id = "plan", semesterId = term.id, name = "Original", courses = emptyList())
    private val base = AppState(listOf(term), listOf(plan), term.id, plan.id)

    @Test fun independentChangesSurviveInEitherOrderDuringAnImport() {
        val added = plan.copy(id = "import", name = "Imported")
        val imported = base.copy(plans = base.plans + added, selectedPlanId = added.id)
        val changes = listOf<(Settings) -> Settings>(
            { it.copy(remindersEnabled = true) },
            { it.copy(reminderAlarmClock = true) },
            { it.copy(reminderMinutes = 30) },
            { it.copy(language = Language.EN) },
            { it.copy(theme = ThemeMode.DARK) },
            { it.copy(showOutOfWeek = false) },
            { it.copy(weekStartsSunday = true) },
            { it.copy(liquidGlassEnabled = true) },
            { it.copy(liquidGlassTinted = true) },
            { it.copy(liquidGlassTintPercent = 73) },
            { it.copy(holidaysEnabled = false) },
            { it.copy(makeupMode = MakeupMode.ON) },
            { it.copy(holidayCalendarFallback = true) },
            { it.copy(holidayAutoUpdate = false) },
            { it.copy(hapticFeedbackEnabled = true) },
            { it.copy(timetableBreakDisplay = TimetableBreakDisplay.BOTH) },
        )
        val expected = imported.copy(settings = changes.fold(base.settings) { s, change -> change(s) })
        for (order in listOf(changes, changes.reversed())) {
            val result = order.fold(imported) { live, change ->
                applyStateChanges(base, base.copy(settings = change(base.settings)), live)
            }
            assertEquals(expected, result)
            assertSame(imported.plans, result.plans)
            assertSame(imported.semesters, result.semesters)
        }
        val disabled = expected.copy(settings = expected.settings.copy(reminderAlarmClock = false))
        val live = expected.copy(settings = expected.settings.copy(reminderMinutes = 15))
        assertEquals(live.settings.copy(reminderAlarmClock = false), applyStateChanges(expected, disabled, live).settings)
    }

    @Test fun renamePreservesConcurrentlyMergedCourses() {
        val course = Course(name = "Math", lessons = listOf(Lesson(weeks = listOf(1), startPeriod = 1, endPeriod = 1)))
        val live = base.copy(plans = listOf(plan.copy(courses = listOf(course))))
        val next = base.copy(plans = listOf(plan.copy(name = "Renamed")))
        val result = applyStateChanges(base, next, live)
        assertEquals("Renamed", result.plan!!.name)
        assertEquals(listOf(course), result.plan!!.courses)
    }

    @Test fun deletingTermCannotLeaveConcurrentOrphanPlan() {
        val live = base.copy(plans = base.plans + Plan(semesterId = term.id, name = "Concurrent", courses = emptyList()))
        val result = applyStateChanges(base, AppState(), live)
        assertEquals(AppState(), result)
    }

    @Test fun renamingADeletedPlanCannotReplaceAConcurrentImport() {
        val imported = plan.copy(id = "import", name = "Imported")
        val current = base.copy(plans = listOf(imported), selectedPlanId = imported.id)
        val edit = base.copy(plans = listOf(plan.copy(name = "Renamed")))
        assertEquals(current, applyStateChanges(base, edit, current))
    }

    @Test fun plansAddedToTheSameTermKeepCommitOrderAndSelection() {
        val first = plan.copy(id = "first")
        val second = plan.copy(id = "second")
        val current = base.copy(plans = listOf(plan, first), selectedPlanId = first.id)
        val edit = base.copy(plans = listOf(plan, second), selectedPlanId = second.id)
        val merged = applyStateChanges(base, edit, current)
        assertEquals(listOf(plan, first, second), merged.plans)
        assertEquals(second.id, merged.selectedPlanId)
    }

    @Test fun unsupportedSystemLocaleDoesNotOverrideExplicitLanguage() {
        val unsupported = Locale.FRENCH
        assertEquals("Settings", UiText(Language.SYSTEM, unsupported).t("设置", "Settings"))
        assertEquals("设置", UiText(Language.ZH_CN, unsupported).t("设置", "Settings"))
        assertEquals("刪除課程", UiText(Language.ZH_TW, unsupported).t("删除课程", "Delete course"))
        assertFalse(UiText(Language.SYSTEM, unsupported).systemSupported)
    }
}
