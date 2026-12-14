package cn.crid.next.ui

import cn.crid.next.core.*

/** Apply one UI action to current data without replacing unrelated concurrent writes. */
internal fun applyStateChanges(base: AppState, next: AppState, current: AppState): AppState {
    val settings = mergeSettings(base.settings, next.settings, current.settings)
    if (base.semesters === next.semesters && base.plans === next.plans &&
        base.selectedSemesterId == next.selectedSemesterId && base.selectedPlanId == next.selectedPlanId) {
        return current.copy(settings = settings)
    }
    val semesters = mergeEntries(base.semesters, next.semesters, current.semesters, Semester::id) { _, edit, _ -> edit }
    val semesterIds = semesters.mapTo(HashSet()) { it.id }
    val plans = mergeEntries(base.plans, next.plans, current.plans, Plan::id) { before, edit, live ->
        live.copy(
            name = if (edit.name != before.name) edit.name else live.name,
            courses = if (edit.courses != before.courses) edit.courses else live.courses,
            semesterId = if (edit.semesterId != before.semesterId) edit.semesterId else live.semesterId,
        )
    }.filter { it.semesterId in semesterIds }
    val requestedSemester = if (next.selectedSemesterId != base.selectedSemesterId) next.selectedSemesterId else current.selectedSemesterId
    val selectedSemester = requestedSemester?.takeIf { it in semesterIds } ?: semesters.firstOrNull()?.id
    val requestedPlan = if (next.selectedPlanId != base.selectedPlanId) next.selectedPlanId else current.selectedPlanId
    val selectedPlan = requestedPlan?.takeIf { id -> plans.any { it.id == id && it.semesterId == selectedSemester } }
        ?: plans.firstOrNull { it.semesterId == selectedSemester }?.id
    return AppState(semesters, plans, selectedSemester, selectedPlan, settings)
}

/** Preserve current order and concurrent additions. An edit cannot resurrect a concurrently deleted entry. */
private inline fun <T : Any> mergeEntries(
    base: List<T>, next: List<T>, current: List<T>, id: (T) -> String, merge: (T, T, T) -> T,
): List<T> {
    if (base === next) return current
    val original = base.associateBy(id)
    val remaining = next.associateByTo(LinkedHashMap(), id)
    return buildList {
        for (live in current) {
            val key = id(live)
            val before = original[key]
            val edit = remaining.remove(key)
            when {
                before == null -> add(live)
                edit == null -> continue
                before == edit -> add(live)
                else -> add(merge(before, edit, live))
            }
        }
        for ((key, entry) in remaining) if (key !in original) add(entry)
    }
}

private fun mergeSettings(old: Settings, changed: Settings, live: Settings): Settings =
    if (old == changed) live else live.copy(
        theme = if (changed.theme != old.theme) changed.theme else live.theme,
        liquidGlassEnabled = if (changed.liquidGlassEnabled != old.liquidGlassEnabled) changed.liquidGlassEnabled else live.liquidGlassEnabled,
        liquidGlassTinted = if (changed.liquidGlassTinted != old.liquidGlassTinted) changed.liquidGlassTinted else live.liquidGlassTinted,
        liquidGlassTintPercent = if (changed.liquidGlassTintPercent != old.liquidGlassTintPercent) changed.liquidGlassTintPercent else live.liquidGlassTintPercent,
        language = if (changed.language != old.language) changed.language else live.language,
        weekStartsSunday = if (changed.weekStartsSunday != old.weekStartsSunday) changed.weekStartsSunday else live.weekStartsSunday,
        holidaysEnabled = if (changed.holidaysEnabled != old.holidaysEnabled) changed.holidaysEnabled else live.holidaysEnabled,
        holidayAutoUpdate = if (changed.holidayAutoUpdate != old.holidayAutoUpdate) changed.holidayAutoUpdate else live.holidayAutoUpdate,
        holidayCalendarFallback = if (changed.holidayCalendarFallback != old.holidayCalendarFallback) changed.holidayCalendarFallback else live.holidayCalendarFallback,
        makeupMode = if (changed.makeupMode != old.makeupMode) changed.makeupMode else live.makeupMode,
        showOutOfWeek = if (changed.showOutOfWeek != old.showOutOfWeek) changed.showOutOfWeek else live.showOutOfWeek,
        timetableBreakDisplay = if (changed.timetableBreakDisplay != old.timetableBreakDisplay) changed.timetableBreakDisplay else live.timetableBreakDisplay,
        hapticFeedbackEnabled = if (changed.hapticFeedbackEnabled != old.hapticFeedbackEnabled) changed.hapticFeedbackEnabled else live.hapticFeedbackEnabled,
        remindersEnabled = if (changed.remindersEnabled != old.remindersEnabled) changed.remindersEnabled else live.remindersEnabled,
        reminderMinutes = if (changed.reminderMinutes != old.reminderMinutes) changed.reminderMinutes else live.reminderMinutes,
        reminderAlarmClock = if (changed.reminderAlarmClock != old.reminderAlarmClock) changed.reminderAlarmClock else live.reminderAlarmClock,
    )
