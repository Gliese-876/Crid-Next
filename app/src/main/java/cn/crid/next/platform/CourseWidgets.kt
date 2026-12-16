package cn.crid.next.platform

import android.app.PendingIntent
import android.app.UiModeManager
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.appwidget.AppWidgetProviderInfo
import android.content.ComponentName
import android.content.Context
import android.graphics.Typeface
import cn.crid.next.ui.OpticalAlignment
import android.content.Intent
import android.content.res.ColorStateList
import android.content.res.Configuration
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.util.TypedValue
import android.view.Gravity
import android.view.LayoutInflater
import android.view.View
import android.view.ViewGroup
import android.view.accessibility.AccessibilityManager
import android.widget.RemoteViews
import android.widget.TextView
import androidx.activity.ComponentActivity
import androidx.activity.SystemBarStyle
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.core.view.WindowCompat
import cn.crid.next.R
import cn.crid.next.core.AppState
import cn.crid.next.core.CourseColors
import cn.crid.next.core.HolidayCalendar
import cn.crid.next.core.Language
import cn.crid.next.core.Occurrence
import cn.crid.next.core.OccurrenceStatus
import cn.crid.next.core.ScheduleEngine
import cn.crid.next.core.ThemeMode
import cn.crid.next.core.courseNameSpacing
import cn.crid.next.core.courseTextSpacing
import cn.crid.next.core.courseLocationSpacing
import cn.crid.next.data.AppRepository
import cn.crid.next.ui.AppMotionHost
import cn.crid.next.ui.WideColorDisplayProvider
import cn.crid.next.ui.LocalButtonHapticsEnabled
import cn.crid.next.ui.UiText
import cn.crid.next.ui.VisualCenterText
import cn.crid.next.ui.alignByVisualCenter
import cn.crid.next.ui.appColorScheme
import cn.crid.next.ui.rememberAppColorScheme
import cn.crid.next.ui.hapticClick
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import java.util.Locale
import kotlin.math.roundToInt

class NextWidgetProvider : CourseWidgetProvider()
class NextStripWidgetProvider : CourseWidgetProvider()
class DayListWidgetProvider : CourseWidgetProvider()
class WeekGlanceWidgetProvider : CourseWidgetProvider()
class WeekBoardWidgetProvider : CourseWidgetProvider()
class TodayWidgetProvider : CourseWidgetProvider()
class WeekWidgetProvider : CourseWidgetProvider()

open class CourseWidgetProvider : AppWidgetProvider() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            AppWidgetManager.ACTION_APPWIDGET_UPDATE,
            AppWidgetManager.ACTION_APPWIDGET_OPTIONS_CHANGED,
            AppWidgetManager.ACTION_APPWIDGET_RESTORED -> {
                // Restoration can dispatch both onRestored and onUpdate. Keep the
                // framework dispatch and all host-size measurements off the UI thread.
                PlatformCoordinator.receiveWidgetUpdate(this, context) { super.onReceive(context, intent) }
            }
            AppWidgetManager.ACTION_APPWIDGET_ENABLED, AppWidgetManager.ACTION_APPWIDGET_DISABLED -> {
                super.onReceive(context, intent)
                PlatformCoordinator.receive(this, context) { PlatformCoordinator.refreshNow(context.applicationContext) }
            }
            else -> super.onReceive(context, intent)
        }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        val repository = AppRepository.get(context)
        CourseWidgets.update(context, ids, repository.state.value, repository.holidays.value)
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) {
        val repository = AppRepository.get(context)
        CourseWidgets.update(context, intArrayOf(id), repository.state.value, repository.holidays.value,
            changedOptions = options)
    }

    override fun onDeleted(context: Context, ids: IntArray) {
        context.getSharedPreferences(CourseWidgets.PREFS, Context.MODE_PRIVATE).edit().apply {
            ids.forEach { remove("theme:$it"); remove("board:$it") }
        }.apply()
    }

    override fun onRestored(context: Context, oldIds: IntArray, newIds: IntArray) {
        val preferences = context.getSharedPreferences(CourseWidgets.PREFS, Context.MODE_PRIVATE)
        val restored = oldIds.zip(newIds).flatMap { (old, new) ->
            listOf("theme:$new" to preferences.getString("theme:$old", "APP"),
                "board:$new" to preferences.getString("board:$old", null))
        }
        preferences.edit().apply {
            oldIds.forEach { remove("theme:$it"); remove("board:$it") }
            restored.forEach { (key, value) -> putString(key, value) }
        }.apply()
        onUpdate(context, AppWidgetManager.getInstance(context), newIds)
    }
}

object CourseWidgets {
    internal const val PREFS = "widget-preferences"
    private const val MAX_VISIBLE_CLASSES = 36
    private const val MAX_SIZE_VARIANTS = 16 // Native limit; equivalent information layouts share one variant.
    internal const val TODAY_MIN_SIZE_DP = 140
    // The minimum leaves room for a date and a complete course card with a two-line name.
    internal const val WEEK_MIN_WIDTH_DP = 245
    internal const val WEEK_MIN_HEIGHT_DP = 280
    private val weekdayViewIds = intArrayOf(R.id.widget_day_0, R.id.widget_day_1, R.id.widget_day_2,
        R.id.widget_day_3, R.id.widget_day_4, R.id.widget_day_5, R.id.widget_day_6)
    private val moreDayViewIds = intArrayOf(R.id.widget_day_more_0, R.id.widget_day_more_1, R.id.widget_day_more_2, R.id.widget_day_more_3, R.id.widget_day_more_4, R.id.widget_day_more_5, R.id.widget_day_more_6)
    private val courseViewIds = intArrayOf(
        R.id.widget_course_0, R.id.widget_course_1, R.id.widget_course_2, R.id.widget_course_3, R.id.widget_course_4, R.id.widget_course_5,
        R.id.widget_course_6, R.id.widget_course_7, R.id.widget_course_8, R.id.widget_course_9, R.id.widget_course_10, R.id.widget_course_11,
        R.id.widget_course_12, R.id.widget_course_13, R.id.widget_course_14, R.id.widget_course_15, R.id.widget_course_16, R.id.widget_course_17,
        R.id.widget_course_18, R.id.widget_course_19, R.id.widget_course_20, R.id.widget_course_21, R.id.widget_course_22, R.id.widget_course_23,
        R.id.widget_course_24, R.id.widget_course_25, R.id.widget_course_26, R.id.widget_course_27, R.id.widget_course_28, R.id.widget_course_29,
        R.id.widget_course_30, R.id.widget_course_31, R.id.widget_course_32, R.id.widget_course_33, R.id.widget_course_34, R.id.widget_course_35,
    )
    private val columnViewIds = intArrayOf(R.id.widget_column_first, R.id.widget_column_second)

    /** Resolve the host-independent light/dark choice once across all sizes in a refresh. */
    internal class Palette(context: Context, val dark: Boolean) {
        private val colors = appColorScheme(context, dark)
        val highContrast =
            (Build.VERSION.SDK_INT >= 34 && (context.getSystemService(UiModeManager::class.java)?.contrast ?: 0f) >= .5f) ||
            (Build.VERSION.SDK_INT >= 36 && context.getSystemService(AccessibilityManager::class.java)?.isHighContrastTextEnabled == true)
        val background = colors.surfaceContainerLow.toArgb()
        val foreground = colors.onSurface.toArgb()
        val secondary = if (highContrast) foreground else colors.onSurfaceVariant.toArgb()
        val accent = if (highContrast) foreground else colors.primary.toArgb()
        val todayFill = colors.primary.toArgb()
        val todayText = colors.onPrimary.toArgb()
        private val swatches = mutableMapOf<Pair<Int, Int>, cn.crid.next.core.CourseSwatch>()

        fun course(occurrence: Occurrence, live: Boolean): cn.crid.next.core.CourseSwatch {
            val course = occurrence.course
            val shade = course.color.takeIf { it != 0 } ?: CourseColors.colorFor(course.name)
            val otherWeek = OccurrenceStatus.OUT_OF_WEEK in occurrence.statuses
            val holiday = OccurrenceStatus.HOLIDAY in occurrence.statuses
            val status = (if (live) 1 else 0) + (if (course.isExam) 2 else 0) +
                (if (otherWeek) 4 else 0) + (if (holiday) 8 else 0)
            return swatches.getOrPut(shade to status) {
                CourseColors.swatch(shade, dark, otherWeek, holiday, background, live, course.isExam)
            }
        }
        val tonal = colors.primaryContainer.toArgb()
        val onTonal = colors.onPrimaryContainer.toArgb()
        val dayContainer = androidx.core.graphics.ColorUtils.blendARGB(background, tonal, .38f)
        val panel = R.drawable.widget_background
        val panelTint = ColorStateList.valueOf(background)
    }

    private fun minimumWeekHeight(fontScale: Float) = WEEK_MIN_HEIGHT_DP + (160 * (fontScale - 1f).coerceAtLeast(0f)).toInt()
    private fun minimumTodayHeight(fontScale: Float) = TODAY_MIN_SIZE_DP + (100 * (fontScale - 1f).coerceAtLeast(0f)).toInt()
    private fun threeLineNameMinimumHeight(fontScale: Float) = 160f + 110f * (fontScale - 1f).coerceAtLeast(0f)
    private fun detailsMinimumHeight(fontScale: Float) = 180f + 110f * (fontScale - 1f).coerceAtLeast(0f)

    private fun twoColumnWidth(fontScale: Float, weekly: Boolean): Float =
        40f + 2f * (if (weekly) 200f else 130f) * fontScale.coerceAtLeast(1f)

    private fun twoColumns(size: SizeF, fontScale: Float, weekly: Boolean): Boolean =
        size.width >= twoColumnWidth(fontScale, weekly)

    private fun compactToday(size: SizeF, fontScale: Float) = size.height < if (fontScale >= 1.5f) 320f else 240f

    private fun usesDigest(size: SizeF, weekly: Boolean, scale: Float) = if (weekly) {
        size.width < WEEK_MIN_WIDTH_DP || size.height < minimumWeekHeight(scale)
    } else {
        size.width < TODAY_MIN_SIZE_DP || size.height < minimumTodayHeight(scale) ||
            compactToday(size, scale) && agendaColumns(size.width, scale) == 3
    }

    // Near-square hosts have room for one clean card without the secondary footer.
    // This selects information density only. The surface follows both host dimensions.
    private fun singleCard(size: SizeF, fontScale: Float, weekly: Boolean): Boolean =
        !weekly && compactToday(size, fontScale) &&
            maxOf(size.width, size.height) <= minOf(size.width, size.height) * 1.25f

    private fun informationLayout(size: SizeF, fontScale: Float, weekly: Boolean): SizeF {
        val paired = twoColumns(size, fontScale, weekly)
        val width = if (paired) twoColumnWidth(fontScale, weekly)
            else (if (weekly) WEEK_MIN_WIDTH_DP else TODAY_MIN_SIZE_DP).toFloat()
        if (weekly) {
            if (!paired && size.width >= 368f && size.height >= 360f && fontScale < 1.5f) {
                return SizeF(368f, 360f)
            }
            val courseHeight = if (!paired) 0f else when {
                size.height >= 640f -> 640f
                size.height >= 480f -> 480f
                else -> 0f
            }
            return SizeF(width, maxOf(minimumWeekHeight(fontScale).toFloat(), courseHeight))
        }
        val fullDayHeight = if (fontScale >= 1.5f) 320f else 240f
        val canonical = SizeF(width, maxOf(minimumTodayHeight(fontScale).toFloat(),
            if (size.height >= fullDayHeight) fullDayHeight else 0f,
            if (size.height >= threeLineNameMinimumHeight(fontScale)) threeLineNameMinimumHeight(fontScale) else 0f,
            if (size.height >= detailsMinimumHeight(fontScale)) detailsMinimumHeight(fontScale) else 0f))
        if (!singleCard(size, fontScale, weekly) && singleCard(canonical, fontScale, weekly)) {
            // Preserve whether there is space for an extra footer in the full-size view.
            return if (size.width > size.height) SizeF(minOf(size.width, canonical.height * 1.25f + 1f), canonical.height)
                else SizeF(canonical.width, minOf(size.height, canonical.width * 1.25f + 1f))
        }
        return canonical
    }

    /** The picker receives only localized examples, never the user's timetable. */
    internal fun publishPreviews(context: Context) {
        if (Build.VERSION.SDK_INT < 35) return
        val manager = AppWidgetManager.getInstance(context)
        val home = AppWidgetProviderInfo.WIDGET_CATEGORY_HOME_SCREEN
        val formatter = DateTimeFormatter.ofPattern("M/d", context.resources.configuration.locales[0])
        val date = LocalDate.now()
        val monday = ScheduleEngine.weekStart(date)
        manager.getInstalledProvidersForPackage(context.packageName, android.os.Process.myUserHandle()).forEach { info ->
            val preset = WidgetPreset.forComponent(info.provider) ?: return@forEach
            if (info.generatedPreviewCategories and home != 0) return@forEach
            val views = RemoteViews(context.packageName, preset.preview)
            if (preset == WidgetPreset.TODAY || preset == WidgetPreset.WEEK) {
                views.setTextViewText(R.id.preview_date, if (preset == WidgetPreset.TODAY) date.format(formatter)
                    else "${monday.format(formatter)}–${monday.plusDays(6).format(formatter)}")
            }
            manager.setWidgetPreview(info.provider, home, views)
        }
    }

    internal fun activeIds(context: Context): IntArray {
        val manager = AppWidgetManager.getInstance(context)
        return WidgetPreset.entries.flatMap { preset ->
            manager.getAppWidgetIds(ComponentName(context, preset.provider)).asList()
        }.toIntArray()
    }

    fun updateAll(context: Context, state: AppState, calendar: HolidayCalendar) =
        update(context, activeIds(context), state, calendar)

    fun update(context: Context, id: Int, state: AppState, calendar: HolidayCalendar) =
        update(context, intArrayOf(id), state, calendar)

    internal fun update(context: Context, ids: IntArray, state: AppState, calendar: HolidayCalendar,
        schedule: WidgetSchedule = WidgetSchedule(state, calendar), changedOptions: Bundle? = null) {
        if (ids.isEmpty()) return
        val manager = AppWidgetManager.getInstance(context)
        val localized = PlatformText.context(context, state.settings.language)
        val preferences = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val palettes = mutableMapOf<Boolean, Palette>()
        val now = LocalDateTime.now()
        ids.forEach { id ->
            val info = manager.getAppWidgetInfo(id) ?: return@forEach
            val preset = WidgetPreset.forComponent(info.provider) ?: return@forEach
            val dark = when (preferences.getString("theme:$id", "APP")) {
                "LIGHT" -> false
                "DARK" -> true
                else -> when (state.settings.theme) {
                    ThemeMode.DARK -> true
                    ThemeMode.LIGHT -> false
                    ThemeMode.SYSTEM -> context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
                }
            }
            val options = changedOptions ?: manager.getAppWidgetOptions(id)
            val sizes = preset.sizes(options, context.resources.configuration.fontScale)
            val palette = palettes.getOrPut(dark) { Palette(context, dark) }
            val boardLayout = if (preset == WidgetPreset.BOARD) BoardLayout.saved(preferences.getString("board:$id", null))
                else BoardLayout.AUTO
            manager.updateAppWidget(id, RemoteViews(sizes.associateWith { size ->
                preset.render(context, localized, id, size, state, calendar, now, schedule, palette, boardLayout)
            }))
        }
    }

    /** Share a canonical RemoteViews variant for every distinct information layout the host needs. */
    internal fun responsiveSizes(options: Bundle, weekly: Boolean, fontScale: Float = 1f): List<SizeF> {
        val minimumWidth = if (weekly) WEEK_MIN_WIDTH_DP else TODAY_MIN_SIZE_DP
        val minimumHeight = if (weekly) minimumWeekHeight(fontScale) else minimumTodayHeight(fontScale)
        val base = SizeF(minimumWidth.toFloat(), minimumHeight.toFloat())
        val requested = widgetHostSizes(options, base)
        val (small, full) = requested.partition { usesDigest(it, weekly, fontScale) }
        // Compact variants are drawn for the real aspect ratio. A landscape strip
        // and a portrait column of equal area are not interchangeable.
        val layouts = small.representativeSizes().toMutableList()
        if (full.isEmpty()) return layouts
        layouts += base
        val anchors = full.map { informationLayout(it, fontScale, weekly) }.distinct()
        for (anchor in anchors) if (anchor !in layouts) layouts += anchor
        // The host picks the largest fitting area. Protect full lists from a
        // shorter, wider compact view winning that comparison in mixed maps.
        for (host in full) {
            if (layouts.size >= MAX_SIZE_VARIANTS) break
            val best = layouts.filter { it.width <= host.width && it.height <= host.height }
                .maxByOrNull { it.width * it.height } ?: continue
            if (usesDigest(best, weekly, fontScale) ||
                informationLayout(best, fontScale, weekly) != informationLayout(host, fontScale, weekly) ||
                singleCard(best, fontScale, weekly) != singleCard(host, fontScale, weekly)) {
                if (host !in layouts) layouts += host
            }
        }
        return layouts.take(MAX_SIZE_VARIANTS)
    }

    internal fun widgetLaunchIntent(context: Context, route: String, date: LocalDate? = null): Intent =
        launchIntent(context, route).setData(Uri.Builder().scheme("crid").authority("widget")
            .appendPath(route).apply { date?.let { appendPath(it.toString()) } }.build())
            .apply { date?.let { putExtra("date", it.toString()) } }

    internal fun layout(context: Context, textContext: Context, id: Int, weekly: Boolean, size: SizeF,
        state: AppState, calendar: HolidayCalendar, dark: Boolean, today: LocalDate = LocalDate.now(),
        now: LocalTime = LocalTime.now(), schedule: WidgetSchedule = WidgetSchedule(state, calendar),
        palette: Palette = Palette(context, dark)): RemoteViews {
        val root = RemoteViews(context.packageName, R.layout.widget_courses)
        val fontScale = context.resources.configuration.fontScale
        val single = singleCard(size, fontScale, weekly)
        val bodyWidth = ((size.width * context.resources.displayMetrics.density).roundToInt() - 2 * dp(context, 16)).coerceAtLeast(1)
        val foreground = palette.foreground
        val secondary = palette.secondary
        root.setInt(R.id.widget_root, "setBackgroundResource", palette.panel)
        root.setColorStateList(R.id.widget_root, "setBackgroundTintList", palette.panelTint)
        root.setTextColor(R.id.widget_title, palette.accent)
        root.setTextColor(R.id.widget_empty, foreground)
        root.setTextViewTextSize(R.id.widget_empty, TypedValue.COMPLEX_UNIT_SP, 14f)
        root.setViewPadding(R.id.widget_empty, 0, 0, 0, 0)
        root.setTextColor(R.id.widget_footer, secondary)
        root.setViewVisibility(R.id.widget_current, View.GONE)
        root.setTextViewText(R.id.widget_current, "")
        root.setViewVisibility(R.id.widget_heading, View.VISIBLE)
        root.removeAllViews(R.id.widget_compact)
        root.setViewVisibility(R.id.widget_compact, View.GONE)
        root.removeAllViews(R.id.widget_empty_panel)
        root.setViewVisibility(R.id.widget_empty_panel, View.GONE)
        root.setViewVisibility(R.id.widget_empty, View.GONE)
        root.setInt(R.id.widget_empty, "setGravity", Gravity.CENTER_VERTICAL)
        val locale = textContext.resources.configuration.locales[0]
        val useDigest = usesDigest(size, weekly, fontScale)
        val compact = !weekly && compactToday(size, fontScale)
        val paired = twoColumns(size, fontScale, weekly)
        val weekOverview = weekly && !paired && !useDigest && size.width >= 368f && size.height >= 360f && fontScale < 1.5f
        val padding = 16
        root.setViewPadding(R.id.widget_root, dp(context, padding), dp(context, padding), dp(context, padding), dp(context, padding))
        root.setTextViewTextSize(R.id.widget_title, TypedValue.COMPLEX_UNIT_SP, if (compact) 16f else 22f)
        val first = if (weekly) ScheduleEngine.weekStart(today, state.settings.weekStartsSunday) else today
        val dates = List(if (weekly) 7 else 1) { first.plusDays(it.toLong()) }
        val shortDate = DateTimeFormatter.ofPattern("M/d", locale)
        val fullDate = if (weekly) DateTimeFormatter.ofPattern("M/d EEEE", locale) else shortDate
        val dateLabel = if (weekly) "${first.format(shortDate)}–${dates.last().format(shortDate)}"
            else today.format(DateTimeFormatter.ofPattern("M/d EEE", locale))
        val headingDate = if (!weekly && size.width < twoColumnWidth(fontScale, weekly))
            today.format(shortDate) else dateLabel
        root.setTextViewText(R.id.widget_title, headingDate)
        val planLabel = listOfNotNull(state.semester?.name, state.plan?.name).joinToString(" · ").take(240)
        val defaultSubtitle = textContext.getString(if (weekly) R.string.platform_week else R.string.platform_today)
        root.setViewVisibility(R.id.widget_subtitle, View.VISIBLE)
        val route = if (weekly) "timetable" else "today"
        val open = openPendingIntent(context, id, route, today)
        listOf(R.id.widget_frame, R.id.widget_root, R.id.widget_body, R.id.widget_compact, R.id.widget_heading, R.id.widget_current,
            R.id.widget_empty, R.id.widget_empty_panel, R.id.widget_footer).forEach {
            root.setOnClickPendingIntent(it, open)
        }
        // Collection fill-in intents require a mutable template; the component is explicitly fixed.
        root.setPendingIntentTemplate(R.id.widget_list, PendingIntent.getActivity(context, id + 100000,
            widgetLaunchIntent(context, route), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE))
        // ListView is supported by RemoteViews; even a single compact card can scroll at large fonts.
        val items = RemoteViews.RemoteCollectionItems.Builder().setHasStableIds(false).setViewTypeCount(4)
        var rowIndex = 0L
        val semester = state.semester
        val plan = state.plan
        val coursesByDay = dates.associateWith { date ->
            val rows = schedule.courses(date)
            if (weekly) rows else rows.filter { it.isActual }
        }
        val total = coursesByDay.values.sumOf { it.size }
        val actual = coursesByDay.values.sumOf { courses -> courses.count { it.isActual } }
        val ready = semester != null && plan != null
        val summary = !weekly && compact && ready
        val agenda = schedule.at(today, now)
        // Resizing a Today widget must not bring back completed meetings.
        val todayFinished = !weekly && actual > 0 && agenda.focus(1).isEmpty()
        val emptyMessage = when {
            semester == null -> R.string.platform_no_semester
            plan == null -> R.string.platform_no_plan
            todayFinished ->
                if (coursesByDay.getValue(today).any { it.isActual && it.course.isExam }) R.string.platform_events_finished
                else R.string.platform_classes_finished
            total == 0 && weekly -> R.string.platform_no_week_classes
            total == 0 -> R.string.platform_no_today_classes
            else -> null
        }
        if (useDigest) {
            // A stable outer root lets the launcher reapply a layout across
            // the list / summary boundary without retaining rows or hit regions.
            root.setRemoteAdapter(R.id.widget_list, items.build())
            root.setViewVisibility(R.id.widget_list, View.GONE)
            root.setViewVisibility(R.id.widget_heading, View.GONE)
            root.setViewVisibility(R.id.widget_footer, View.GONE)
            if (emptyMessage != null) {
                val message = textContext.getString(emptyMessage)
                val inset = dp(context, 8)
                root.setViewPadding(R.id.widget_root, inset, inset, inset, inset)
                root.setTextViewText(R.id.widget_empty, message)
                root.setTextViewTextSize(R.id.widget_empty, TypedValue.COMPLEX_UNIT_SP,
                    widgetMessageSize(context, message, size.width - 16, size.height - 16, 14f))
                root.setInt(R.id.widget_empty, "setGravity", Gravity.CENTER)
                root.setViewVisibility(R.id.widget_empty, View.VISIBLE)
            } else {
                val digest = WidgetDigest(context, textContext, id, size, state, today.atTime(now), schedule, palette)
                root.setViewPadding(R.id.widget_root, 0, 0, 0, 0)
                root.setInt(R.id.widget_root, "setBackgroundResource", 0)
                root.addView(R.id.widget_compact, if (weekly) digest.week(board = true) else digest.today())
                root.setViewVisibility(R.id.widget_compact, View.VISIBLE)
            }
            return root
        }
        val focusedCourses = if (summary) agenda.focus(if (paired) 2 else 1) else emptyList()
        val focus = focusedCourses.firstOrNull()
        val active = agenda.primary
        // Keep the week in calendar order, but put today's next room above the scrollable rows.
        val upcoming = if (weekly && ready && active == null) agenda.focus(1).firstOrNull() else null
        val fullBleed = summary && !paired && focus != null && fontScale <= 1.3f
        val subtitle = when {
            active != null -> textContext.progressLabel(active)
            focus != null || upcoming != null -> textContext.getString(R.string.platform_class_next)
            else -> defaultSubtitle
        }
        val headline = (active ?: upcoming)?.takeUnless { compact }?.let { current ->
            listOf("${current.start}–${current.end}", courseNameSpacing(current.course.name).take(120),
                courseLocationSpacing(current.lesson.location).take(100)).filter { it.isNotBlank() }.joinToString(" · ")
        }
        if (headline != null) {
            root.setTextViewText(R.id.widget_current, headline)
            root.setTextColor(R.id.widget_current, foreground)
            root.setViewVisibility(R.id.widget_current, View.VISIBLE)
        }
        root.setTextColor(R.id.widget_subtitle, if (active != null) palette.todayText else palette.onTonal)
        root.setColorStateList(R.id.widget_subtitle, "setBackgroundTintList",
            ColorStateList.valueOf(if (active != null) palette.todayFill else palette.tonal))
        root.setTextViewText(R.id.widget_subtitle, subtitle)
        // A single next class owns the entire small widget. This leaves the full
        // 16 dp host inset for its name and room even on a 140 dp home-screen slot.
        if (fullBleed) {
            val tone = palette.course(focus, active != null)
            root.setColorStateList(R.id.widget_root, "setBackgroundTintList", ColorStateList.valueOf(tone.fill))
            for (label in listOf(R.id.widget_title, R.id.widget_footer)) {
                root.setTextColor(label, tone.content)
            }
            root.setTextColor(R.id.widget_subtitle, tone.fill)
            root.setColorStateList(R.id.widget_subtitle, "setBackgroundTintList", ColorStateList.valueOf(tone.content))
        }
        val headingHeight = alignWidgetHeading(context, root, bodyWidth, headingDate, if (compact) 16f else 22f, subtitle)
        root.setContentDescription(R.id.widget_heading, listOfNotNull(defaultSubtitle, dateLabel, planLabel,
            subtitle.takeIf { it != defaultSubtitle }, headline).filter(String::isNotBlank).joinToString(" · "))
        if (emptyMessage != null) {
            root.setRemoteAdapter(R.id.widget_list, items.build())
            root.setViewVisibility(R.id.widget_list, View.GONE)
            root.setViewVisibility(R.id.widget_footer, View.GONE)
            showEmptyScene(context, root, size, headingHeight,
                textContext.getString(emptyMessage), foreground, dark, open,
                when {
                    !ready -> EmptyScene.PREPARE
                    actual > 0 -> EmptyScene.FINISHED
                    else -> EmptyScene.REST
                })
            return root
        }
        var displayed = 0
        var compactCardsVisible = false
        if (summary) {
            if (focus != null) {
                val fillBody = (paired || single) && fontScale <= 1.3f
                val card = if (paired) coursePair(context, textContext, focusedCourses, palette, agenda, size,
                    compactWidgetId = id.takeIf { fillBody })
                    else courseRow(context, textContext, focus, palette, agenda, size,
                        essentialsOnly = size.height < detailsMinimumHeight(fontScale),
                        nested = fillBody, fillHeight = fillBody, standalone = fullBleed,
                        maximumNameLines = 2.takeIf { single && fillBody && size.height < detailsMinimumHeight(fontScale) })
                if (fillBody) {
                    if (!paired) card.setOnClickPendingIntent(R.id.widget_course_body,
                        openPendingIntent(context, id, "today", focus.date))
                    root.addView(R.id.widget_compact, card)
                    root.setViewVisibility(R.id.widget_compact, View.VISIBLE)
                    compactCardsVisible = true
                } else {
                    items.addItem(rowIndex++, card)
                }
                displayed = focusedCourses.size
            }
            root.setTextViewText(R.id.widget_footer, textContext.getString(
                if (total > displayed) R.string.platform_widget_other_courses else R.string.platform_widget_view_day,
                (total - displayed).coerceAtLeast(0)))
        } else if (ready && paired) {
            if (weekly) {
                val perDay = when {
                    size.height >= 640f -> 5
                    size.height >= 480f -> 4
                    else -> 3
                }
                dates.chunked(2).forEach { days ->
                    val pair = columnsRow(context)
                    pair.setOnClickFillInIntent(R.id.widget_columns, Intent().putExtra("date", days.first().toString()))
                    days.forEachIndexed { column, date ->
                        pair.setOnClickFillInIntent(columnViewIds[column], Intent().putExtra("date", date.toString()))
                        val dayIndex = dates.indexOf(date)
                        val courses = coursesByDay.getValue(date)
                        val dateId = weekdayViewIds[dayIndex]
                        val label = date.format(fullDate) +
                            if (courses.isEmpty()) " · ${textContext.getString(R.string.platform_widget_day_off)}" else ""
                        val columnsWidth = bodyWidth - dp(context, 8)
                        val dayWidth = if (column == 0) columnsWidth / 2 else columnsWidth - columnsWidth / 2
                        pair.addView(columnViewIds[column], dayHeader(context, label,
                            if (date == today) palette.accent else secondary, date, dayWidth, dateId, nested = true))
                        pair.setOnClickFillInIntent(dateId, Intent().putExtra("date", date.toString()))
                        agenda.visible(courses, perDay).forEach { course ->
                            val courseId = courseViewIds[displayed++]
                            val card = courseRow(context, textContext, course, palette, agenda,
                                SizeF((size.width - 40f) / 2f, size.height), rootId = courseId, nested = true)
                            pair.addView(columnViewIds[column], card)
                            // API 31 only marks the top-level collection item as a collection child.
                            pair.setOnClickFillInIntent(courseId, Intent().putExtra("date", date.toString()))
                        }
                        if (courses.size > perDay) {
                            val moreId = moreDayViewIds[dayIndex]
                            pair.addView(columnViewIds[column], dayHeader(context,
                                textContext.getString(R.string.platform_widget_more_day_classes, courses.size - perDay),
                                secondary, date, dayWidth, moreId, nested = true))
                            pair.setOnClickFillInIntent(moreId, Intent().putExtra("date", date.toString()))
                        }
                    }
                    items.addItem(rowIndex++, pair)
                }
                root.setTextViewText(R.id.widget_footer, textContext.widgetCount(actual, total, weekly = true))
            } else {
                val courses = agenda.visible(coursesByDay.getValue(today), MAX_VISIBLE_CLASSES)
                courses.chunked(2).forEach { pair ->
                    items.addItem(rowIndex++, coursePair(context, textContext, pair, palette, agenda, size))
                }
                displayed = courses.size
                root.setTextViewText(R.id.widget_footer, textContext.widgetCount(actual, total, false, displayed))
            }
        } else if (ready) {
            if (weekOverview) {
                val overview = RemoteViews(context.packageName, R.layout.widget_week_overview)
                overview.removeAllViews(R.id.widget_week_grid)
                overview.setOnClickFillInIntent(R.id.widget_week_grid, Intent().putExtra("date", today.toString()))
                val weekday = DateTimeFormatter.ofPattern("EEEEE", locale)
                dates.forEachIndexed { index, date ->
                    val courses = coursesByDay.getValue(date)
                    val count = courses.count { it.isActual }
                    val dayId = weekdayViewIds[index]
                    val day = RemoteViews(context.packageName, R.layout.widget_day_summary, dayId)
                    setCenteredDayLabel(day, context, R.id.widget_day_weekday, date.format(weekday), 12f)
                    setCenteredDayLabel(day, context, R.id.widget_day_number, date.dayOfMonth.toString(), 17f, 2, true)
                    val dayCount = when {
                        count > 0 -> count.toString()
                        courses.isNotEmpty() -> textContext.getString(R.string.platform_widget_day_off)
                        else -> ""
                    }
                    setCenteredDayLabel(day, context, R.id.widget_day_count, dayCount, 12f, 3)
                    day.setTextViewText(R.id.widget_day_extra, if (courses.size > count) textContext.getString(R.string.platform_widget_day_entries, courses.size) else "")
                    day.setViewVisibility(R.id.widget_day_extra, if (courses.size > count) View.VISIBLE else View.GONE)
                    listOf(R.id.widget_day_weekday, R.id.widget_day_count, R.id.widget_day_extra).forEach {
                        day.setTextColor(it, if (date == today) palette.todayText else secondary)
                    }
                    day.setTextColor(R.id.widget_day_number, if (date == today) palette.todayText else foreground)
                    day.setInt(dayId, "setBackgroundResource", if (date == today) R.drawable.widget_course_fill else 0)
                    if (date == today) day.setColorStateList(dayId, "setBackgroundTintList", ColorStateList.valueOf(palette.todayFill))
                    day.setContentDescription(dayId, date.format(fullDate) + " · " +
                        textContext.widgetCount(count, courses.size, weekly = false))
                    overview.addView(R.id.widget_week_grid, day)
                    // Keep the action on the collection item: API 31 does not propagate its collection
                    // flag to nested RemoteViews. Unique day roots remain ordinary clickable descendants.
                    overview.setOnClickFillInIntent(dayId, Intent().putExtra("date", date.toString()))
                }
                items.addItem(rowIndex++, overview)
            }
            val limits = if (weekly && total > MAX_VISIBLE_CLASSES) agenda.weekLimits(coursesByDay, MAX_VISIBLE_CLASSES) else null
            coursesByDay.forEach { (date, courses) ->
                // The seven-day overview keeps every date tappable. Repeating
                // empty days below it can push today's first class off screen.
                if (weekOverview && courses.isEmpty()) return@forEach
                if (weekly) {
                    val label = date.format(fullDate) +
                        if (courses.isEmpty()) " · ${textContext.getString(R.string.platform_widget_day_off)}" else ""
                    items.addItem(rowIndex++, dayHeader(context, label, if (date == today) palette.accent else secondary, date, bodyWidth))
                }
                val visible = agenda.visible(courses, limits?.getValue(date) ?: MAX_VISIBLE_CLASSES)
                for (course in visible) {
                    items.addItem(rowIndex++, courseRow(context, textContext, course, palette, agenda, size))
                }
                displayed += visible.size
            }
            root.setTextViewText(R.id.widget_footer, textContext.widgetCount(actual, total, weekly, displayed))
        }
        root.setRemoteAdapter(R.id.widget_list, items.build())
        val showList = ready && !compactCardsVisible
        root.setViewVisibility(R.id.widget_list, if (showList) View.VISIBLE else View.GONE)
        val footerFits = if (weekly) size.height >= 320f else !compact ||
            size.height >= (if (paired) 220f else 180f) + 100f * (fontScale - 1f).coerceAtLeast(0f)
        root.setViewVisibility(R.id.widget_footer, if (ready && footerFits && !single) View.VISIBLE else View.GONE)
        return root
    }

    internal fun setCenteredDayLabel(
        views: RemoteViews, context: Context, id: Int, text: String, size: Float,
        top: Int = 0, bold: Boolean = false, bottom: Int = 0,
    ) {
        val font = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
        val px = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, size, context.resources.displayMetrics)
        // A centered TextView moves by half the difference of its edge insets.
        val inset = (OpticalAlignment.shift(text, font, px) * 2f).roundToInt()
        views.setTextViewText(id, text)
        views.setViewPadding(id, inset.coerceAtLeast(0), dp(context, top), (-inset).coerceAtLeast(0), dp(context, bottom))
    }

    // Match the launcher's XML dimensions and RemoteViews layout sizes at fractional densities.
    private fun dp(context: Context, value: Int) = (value * context.resources.displayMetrics.density).roundToInt()

    private fun measureWidgetView(view: View, widthSpec: Int,
        heightSpec: Int = View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED)) {
        view.measure(widthSpec, heightSpec)
        view.layout(0, 0, view.measuredWidth, view.measuredHeight)
    }

    private fun alignWidgetHeading(context: Context, root: RemoteViews, width: Int,
        title: String, titleSp: Float, subtitle: String): Int {
        val heading = LayoutInflater.from(context).inflate(R.layout.widget_heading, null)
        heading.findViewById<TextView>(R.id.widget_title).apply {
            text = title
            setTextSize(TypedValue.COMPLEX_UNIT_SP, titleSp)
        }
        heading.findViewById<TextView>(R.id.widget_subtitle).text = subtitle
        val widthSpec = View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY)
        measureWidgetView(heading, widthSpec)
        listOf(R.id.widget_title, R.id.widget_subtitle).forEach { id ->
            val label = heading.findViewById<TextView>(id)
            centerWidgetText(label)
            root.setViewPadding(id, label.paddingLeft, label.paddingTop, label.paddingRight, label.paddingBottom)
        }
        measureWidgetView(heading, widthSpec)
        return heading.measuredHeight
    }

    private fun alignEmptyText(context: Context, root: RemoteViews, message: String, width: Int, height: Int, gravity: Int) {
        if (width <= 0 || height <= 0) return
        val label = LayoutInflater.from(context).inflate(R.layout.widget_courses, null)
            .findViewById<TextView>(R.id.widget_empty).apply { text = message; this.gravity = gravity }
        measureWidgetView(label, View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
            View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY))
        centerWidgetText(label, fixedHeight = true)
        root.setViewPadding(R.id.widget_empty, label.paddingLeft, label.paddingTop, label.paddingRight, label.paddingBottom)
    }

    private enum class EmptyScene { REST, FINISHED, PREPARE }

    private fun showEmptyScene(context: Context, root: RemoteViews, size: SizeF, headingHeight: Int,
        message: String, foreground: Int, dark: Boolean, open: PendingIntent, scene: EmptyScene) {
        val fontScale = context.resources.configuration.fontScale
        val wide = size.width >= 280f && size.width / size.height >= 1.5f
        val density = context.resources.displayMetrics.density
        val bodyWidth = ((size.width * density).roundToInt() - 2 * dp(context, 16)).coerceAtLeast(1)
        val resource = if (wide) R.layout.widget_empty_wide else R.layout.widget_empty_stacked
        val inflater = LayoutInflater.from(context)
        val bodyHeight = (size.height * density).roundToInt() - 2 * dp(context, 16) - headingHeight
        // Measure the resource TextView itself so its font fallback, line spacing and padding
        // match the launcher. CJK fallback lines can be taller than a bare StaticLayout.
        val caption = inflater.inflate(resource, null).findViewById<TextView>(R.id.widget_empty_caption)
        caption.text = message
        val wideArtHeight = minOf(dp(context, 128), bodyHeight * 3 / 4, bodyWidth / 5)
        val wideArtWidth = wideArtHeight * 2
        val captionWidth = if (wide) (bodyWidth - wideArtWidth).coerceAtLeast(1) else bodyWidth
        val captionWidthSpec = View.MeasureSpec.makeMeasureSpec(captionWidth,
            if (wide) View.MeasureSpec.AT_MOST else View.MeasureSpec.EXACTLY)
        measureWidgetView(caption, captionWidthSpec)
        centerWidgetText(caption)
        measureWidgetView(caption, captionWidthSpec)
        val illustrationHeight = if (wide) wideArtHeight else
            minOf(dp(context, 160), bodyWidth / 2, bodyHeight * 3 / 5, bodyHeight - caption.measuredHeight)
        // Text remains complete at large font sizes; decoration uses only the remaining space.
        if (fontScale > 1.3f || caption.measuredHeight > bodyHeight || illustrationHeight < dp(context, 28)) {
            root.setTextViewText(R.id.widget_empty, message)
            root.setInt(R.id.widget_empty, "setGravity", Gravity.CENTER)
            alignEmptyText(context, root, message, bodyWidth, bodyHeight, Gravity.CENTER)
            root.setViewVisibility(R.id.widget_empty, View.VISIBLE)
            return
        }
        val view = RemoteViews(context.packageName, resource)
        val illustration = when (scene) {
            EmptyScene.REST -> if (dark) R.drawable.widget_scene_rest_dark else R.drawable.widget_scene_rest_light
            EmptyScene.FINISHED -> if (dark) R.drawable.widget_scene_finished_dark else R.drawable.widget_scene_finished_light
            EmptyScene.PREPARE -> if (dark) R.drawable.widget_scene_prepare_dark else R.drawable.widget_scene_prepare_light
        }
        view.setImageViewResource(R.id.widget_empty_art, illustration)
        view.setViewLayoutHeight(R.id.widget_empty_art, illustrationHeight.toFloat(), TypedValue.COMPLEX_UNIT_PX)
        if (wide) {
            view.setViewLayoutWidth(R.id.widget_empty_art, wideArtWidth.toFloat(), TypedValue.COMPLEX_UNIT_PX)
            view.setViewLayoutWidth(R.id.widget_empty_caption, caption.measuredWidth.toFloat(), TypedValue.COMPLEX_UNIT_PX)
        }
        view.setTextViewText(R.id.widget_empty_caption, message)
        view.setViewPadding(R.id.widget_empty_caption, caption.paddingLeft, caption.paddingTop, caption.paddingRight, caption.paddingBottom)
        view.setTextColor(R.id.widget_empty_caption, foreground)
        view.setOnClickPendingIntent(R.id.widget_empty_scene, open)
        root.addView(R.id.widget_empty_panel, view)
        root.setViewVisibility(R.id.widget_empty_panel, View.VISIBLE)
    }

    internal fun openPendingIntent(context: Context, id: Int, route: String, date: LocalDate): PendingIntent =
        PendingIntent.getActivity(context, id, widgetLaunchIntent(context, route, date),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    private fun columnsRow(context: Context) = RemoteViews(context.packageName, R.layout.widget_columns).apply {
        columnViewIds.forEach(::removeAllViews)
    }

    private fun coursePair(context: Context, textContext: Context, courses: List<Occurrence>,
        palette: Palette, agenda: WidgetAgenda, size: SizeF, compactWidgetId: Int? = null): RemoteViews = columnsRow(context).apply {
        if (compactWidgetId == null) {
            setOnClickFillInIntent(R.id.widget_columns, Intent().putExtra("date", courses.first().date.toString()))
        } else {
            setOnClickPendingIntent(R.id.widget_columns, openPendingIntent(context, compactWidgetId, "today", courses.first().date))
        }
        if (compactWidgetId != null) {
            listOf(R.id.widget_columns, *columnViewIds.toTypedArray()).forEach {
                setViewLayoutHeight(it, ViewGroup.LayoutParams.MATCH_PARENT.toFloat(), TypedValue.COMPLEX_UNIT_PX)
            }
        }
        val single = courses.size == 1
        setViewVisibility(R.id.widget_column_second, if (single) View.GONE else View.VISIBLE)
        val spacing = if (single) 0f else 4f
        setViewLayoutMargin(R.id.widget_column_first, RemoteViews.MARGIN_END, spacing, TypedValue.COMPLEX_UNIT_DIP)
        courses.forEachIndexed { index, course ->
            val courseId = courseViewIds[index]
            addView(columnViewIds[index], courseRow(context, textContext, course, palette, agenda,
                SizeF((size.width - 32f - spacing) / courses.size, size.height),
                essentialsOnly = size.height < detailsMinimumHeight(context.resources.configuration.fontScale),
                rootId = courseId, nested = true, fillHeight = compactWidgetId != null,
                surface = if (single) R.drawable.widget_course_fill else if (index == 0) R.drawable.widget_leading
                          else R.drawable.widget_trailing))
            if (compactWidgetId == null) {
                setOnClickFillInIntent(columnViewIds[index], Intent().putExtra("date", course.date.toString()))
                setOnClickFillInIntent(courseId, Intent().putExtra("date", course.date.toString()))
            } else {
                setOnClickPendingIntent(columnViewIds[index], openPendingIntent(context, compactWidgetId, "today", course.date))
                setOnClickPendingIntent(courseId, openPendingIntent(context, compactWidgetId, "today", course.date))
            }
        }
    }

    private fun dayHeader(context: Context, label: String, color: Int, date: LocalDate, width: Int,
        rootId: Int = R.id.widget_day, nested: Boolean = false): RemoteViews =
        RemoteViews(context.packageName, R.layout.widget_day_header, rootId).apply {
            val view = (LayoutInflater.from(context).inflate(R.layout.widget_day_header, null) as TextView).apply { text = label }
            val widthSpec = View.MeasureSpec.makeMeasureSpec(width.coerceAtLeast(1), View.MeasureSpec.EXACTLY)
            measureWidgetView(view, widthSpec)
            centerWidgetText(view, fixedHeight = view.height <= view.minHeight)
            setTextViewText(rootId, label)
            setViewPadding(rootId, view.paddingLeft, view.paddingTop, view.paddingRight, view.paddingBottom)
            setTextColor(rootId, color)
            if (!nested) setOnClickFillInIntent(rootId, Intent().putExtra("date", date.toString()))
        }

    /** Exams and classes share the total. Mention extra rows only when some are inactive. */
    private fun Context.widgetCount(actual: Int, total: Int, weekly: Boolean, displayed: Int = total): String {
        if (displayed < total) return getString(R.string.platform_more_courses, total - displayed)
        val count = if (actual == total) resources.getQuantityString(R.plurals.platform_widget_events, total, total)
            else getString(R.string.platform_widget_scheduled_total, actual, total)
        return getString(if (weekly) R.string.platform_widget_week_count else R.string.platform_widget_total_count, count)
    }

    private fun Context.progressLabel(occurrence: Occurrence): String =
        getString(if (occurrence.course.isExam) R.string.platform_widget_exam_now else R.string.platform_class_now)

    private fun courseRow(context: Context, textContext: Context, occurrence: Occurrence,
        palette: Palette, agenda: WidgetAgenda, size: SizeF, essentialsOnly: Boolean = false,
        rootId: Int = R.id.widget_course_body, nested: Boolean = false, fillHeight: Boolean = false,
        maximumNameLines: Int? = null, standalone: Boolean = false,
        surface: Int = R.drawable.widget_course_fill): RemoteViews {
        val fontScale = context.resources.configuration.fontScale
        val wide = !standalone && fontScale <= 1.1f &&
            (size.width >= 300f || fillHeight && size.width >= 252f)
        val row = RemoteViews(context.packageName,
            if (wide) R.layout.widget_course_wide else R.layout.widget_course_row, rootId)
        if (fillHeight) {
            row.setViewPadding(rootId, 0, 0, 0, 0)
            listOf(rootId, R.id.widget_course_surface, R.id.widget_course_content).forEach {
                row.setViewLayoutHeight(it, ViewGroup.LayoutParams.MATCH_PARENT.toFloat(), TypedValue.COMPLEX_UNIT_PX)
            }
            row.setInt(R.id.widget_course_content, "setGravity", Gravity.CENTER_VERTICAL)
        }
        val fullDayHeight = if (fontScale >= 1.5f) 320f else 240f
        val shortCard = size.height < threeLineNameMinimumHeight(fontScale)
        val verticalPadding = when {
            standalone -> 0
            shortCard -> 6
            size.height < fullDayHeight -> 8
            else -> 12
        }
        val inset = if (standalone) 0 else dp(context, 12)
        row.setViewPadding(R.id.widget_course_content, inset, dp(context, verticalPadding), inset, dp(context, verticalPadding))
        val nameSize = when {
            standalone && size.height >= 180f -> 21f
            standalone && fontScale <= 1.1f -> 18f
            fillHeight && !shortCard && size.width >= 144f && fontScale <= 1.05f -> 16f
            fillHeight || shortCard -> 14f
            else -> 16f
        }
        row.setTextViewTextSize(R.id.widget_course_name, TypedValue.COMPLEX_UNIT_SP, nameSize)
        row.setTextViewTextSize(R.id.widget_course_location, TypedValue.COMPLEX_UNIT_SP, if (standalone || !fillHeight) 13f else 12f)
        row.setTextViewTextSize(R.id.widget_course_time, TypedValue.COMPLEX_UNIT_SP, if (standalone && size.width >= 160f) 14f else 12f)
        row.setViewPadding(R.id.widget_course_name, 0, dp(context, when {
            standalone && size.height >= 160f -> 6
            standalone || (!shortCard && !fillHeight && !wide) -> 3
            else -> 0
        }), 0, 0)
        row.setViewPadding(R.id.widget_course_location, 0, dp(context, if (shortCard) 0 else 2), 0, 0)
        val outOfWeek = OccurrenceStatus.OUT_OF_WEEK in occurrence.statuses
        val holiday = OccurrenceStatus.HOLIDAY in occurrence.statuses
        val active = agenda.contains(occurrence)
        val swatch = palette.course(occurrence, active)
        val makeup = occurrence.isActual && OccurrenceStatus.MAKEUP in occurrence.statuses
        val status = buildList {
            if (outOfWeek) add(textContext.getString(R.string.platform_out_of_week))
            if (holiday) add(textContext.getString(R.string.platform_no_class))
        }.joinToString(" · ")
        // Every string is also included in the spoken description for each
        // size. Bound unusually long imports by the space for three text lines.
        val name = courseNameSpacing(occurrence.course.name).widgetExcerpt(128)
        val teacher = courseTextSpacing(occurrence.lesson.teacher).widgetExcerpt(64)
        val location = courseLocationSpacing(occurrence.lesson.location).widgetExcerpt(96)
        val detail = listOf(location, teacher, status).filter { it.isNotBlank() }.joinToString("\n")
        val exam = occurrence.course.isExam
        val label = when {
            exam -> textContext.getString(R.string.platform_widget_exam)
            makeup -> textContext.getString(R.string.platform_widget_makeup)
            else -> ""
        }
        row.setTextViewText(R.id.widget_course_name, name)
        row.setViewVisibility(R.id.widget_event_symbol, if (exam || makeup) View.VISIBLE else View.GONE)
        if (exam || makeup) {
            row.setImageViewResource(R.id.widget_event_symbol, if (exam) R.drawable.ms_edit_document else R.drawable.ms_event_upcoming)
            row.setColorStateList(R.id.widget_event_symbol, "setImageTintList", ColorStateList.valueOf(swatch.content))
            row.setContentDescription(R.id.widget_event_symbol, label)
        }
        row.setViewVisibility(R.id.widget_course_active, if (active) View.VISIBLE else View.GONE)
        if (active) row.setColorStateList(R.id.widget_course_active, "setImageTintList", ColorStateList.valueOf(swatch.content))
        row.setTextViewText(R.id.widget_course_time, "${occurrence.start}–${occurrence.end}")
        row.setTextViewText(R.id.widget_course_teacher, teacher)
        row.setTextViewText(R.id.widget_course_location, location)
        row.setTextViewText(R.id.widget_course_detail, status)
        listOf(R.id.widget_course_name, R.id.widget_course_time, R.id.widget_course_teacher,
            R.id.widget_course_location, R.id.widget_course_detail).forEach { row.setTextColor(it, swatch.content) }
        row.setViewVisibility(R.id.widget_course_teacher, if (!essentialsOnly && teacher.isNotBlank()) View.VISIBLE else View.GONE)
        row.setViewVisibility(R.id.widget_course_location, if (location.isNotBlank()) View.VISIBLE else View.GONE)
        row.setViewVisibility(R.id.widget_course_detail, if (!essentialsOnly && status.isNotBlank()) View.VISIBLE else View.GONE)
        row.setInt(R.id.widget_course_time, "setMaxLines", if (fontScale >= 1.3f || exam || makeup) 2 else 1)
        row.setInt(R.id.widget_course_name, "setMaxLines",
            maximumNameLines ?: if (shortCard || standalone) 2 else 3)
        listOf(R.id.widget_course_teacher, R.id.widget_course_location).forEach {
            row.setInt(it, "setMaxLines", if (size.height >= fullDayHeight) 2 else 1)
        }
        row.setInt(R.id.widget_course_surface, "setBackgroundResource", if (outOfWeek) R.drawable.widget_course_outline else surface)
        val fill = if (standalone) Color.TRANSPARENT else if (outOfWeek) swatch.outline else swatch.fill
        row.setColorStateList(R.id.widget_course_surface, "setBackgroundTintList", ColorStateList.valueOf(fill))
        row.setViewVisibility(R.id.widget_course_holiday, if (holiday) View.VISIBLE else View.GONE)
        row.setColorStateList(R.id.widget_course_holiday, "setImageTintList", ColorStateList.valueOf(swatch.hatch))
        // Agenda rows grow with text (including large system fonts), not lesson duration.
        row.setContentDescription(rootId, listOf(if (makeup) textContext.getString(R.string.platform_makeup) else label, name,
            if (active) textContext.progressLabel(occurrence) else "", "${occurrence.start}–${occurrence.end}", detail)
            .filter { it.isNotBlank() }.joinToString(", "))
        if (!nested) row.setOnClickFillInIntent(rootId, Intent().putExtra("date", occurrence.date.toString()))
        return row
    }

}

/** Each preset uses the same configuration activity and stores its own theme per instance. */
@OptIn(ExperimentalMaterial3Api::class)
class WidgetConfigurationActivity : ComponentActivity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val repository = AppRepository.get(applicationContext)
        enableEdgeToEdge(
            statusBarStyle = SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT),
            navigationBarStyle = SystemBarStyle.auto(Color.TRANSPARENT, Color.TRANSPARENT),
        )
        window.isNavigationBarContrastEnforced = false
        val id = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, AppWidgetManager.INVALID_APPWIDGET_ID)
        setResult(RESULT_CANCELED, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id))
        if (id == AppWidgetManager.INVALID_APPWIDGET_ID) { finish(); return }
        val preferences = getSharedPreferences(CourseWidgets.PREFS, MODE_PRIVATE)
        val modes = listOf("APP", "LIGHT", "DARK")
        val labels = listOf(R.string.platform_follow_app, R.string.platform_light, R.string.platform_dark)
        setContent {
            AppMotionHost {
                ConfigureWidget(repository, id, preferences, modes, labels)
            }
        }
    }

    @Composable
    private fun ConfigureWidget(repository: AppRepository, id: Int, preferences: android.content.SharedPreferences,
        modes: List<String>, labels: List<Int>) {
        val state by repository.state.collectAsState()
        val configuration = LocalConfiguration.current
        val appDark = when (state.settings.theme) {
            ThemeMode.DARK -> true
            ThemeMode.LIGHT -> false
            ThemeMode.SYSTEM -> isSystemInDarkTheme()
        }
        val textContext = remember(state.settings.language, configuration) {
            PlatformText.context(this, state.settings.language)
        }
        val text = remember(state.settings.language, configuration.locales) {
            UiText(state.settings.language, configuration.locales[0])
        }
        val preset = remember(id) {
            AppWidgetManager.getInstance(this).getAppWidgetInfo(id)?.provider?.let(WidgetPreset::forComponent)
                ?: WidgetPreset.TODAY
        }
        var layout by rememberSaveable(id) {
            mutableStateOf(BoardLayout.saved(preferences.getString("board:$id", null)))
        }
        var mode by rememberSaveable(id) {
            mutableStateOf(preferences.getString("theme:$id", "APP").takeIf { it in modes } ?: "APP")
        }
        val dark = when (mode) {
            "LIGHT" -> false
            "DARK" -> true
            else -> appDark
        }
        SideEffect {
            WindowCompat.getInsetsController(window, window.decorView).apply {
                isAppearanceLightStatusBars = !dark
                isAppearanceLightNavigationBars = !dark
            }
            window.isNavigationBarContrastEnforced = false
        }
        WideColorDisplayProvider {
            CompositionLocalProvider(LocalButtonHapticsEnabled provides state.settings.hapticFeedbackEnabled) {
                MaterialExpressiveTheme(colorScheme = rememberAppColorScheme(dark),
                    motionScheme = MotionScheme.expressive()) {
                    Surface(Modifier.fillMaxSize().testTag("widget_configuration"), color = MaterialTheme.colorScheme.background) {
                        Box(Modifier.fillMaxSize().windowInsetsPadding(WindowInsets.safeDrawing.union(WindowInsets.ime)),
                            contentAlignment = Alignment.TopCenter) {
                            Column(Modifier.widthIn(max = 640.dp).fillMaxSize().verticalScroll(rememberScrollState())
                                .testTag("widget_configuration_scroll")
                                .padding(horizontal = 24.dp).padding(top = 26.dp, bottom = 24.dp),
                                verticalArrangement = Arrangement.spacedBy(24.dp)) {
                                Text(textContext.getString(R.string.platform_widget_theme),
                                    style = MaterialTheme.typography.headlineMediumEmphasized, fontWeight = FontWeight.SemiBold,
                                    modifier = Modifier.testTag("widget_configuration_title"))
                                androidx.compose.runtime.key(dark, textContext, preset, layout) {
                                    androidx.compose.ui.viewinterop.AndroidView(
                                        modifier = Modifier.align(Alignment.CenterHorizontally).testTag("widget_preview")
                                            .width(preset.previewSize.width.dp).height(preset.previewSize.height.dp),
                                        factory = {
                                            val ui = Configuration(textContext.resources.configuration)
                                            ui.uiMode = (ui.uiMode and Configuration.UI_MODE_NIGHT_MASK.inv()) or
                                                if (dark) Configuration.UI_MODE_NIGHT_YES else Configuration.UI_MODE_NIGHT_NO
                                            val preview = textContext.createConfigurationContext(ui)
                                            val view = if (preset == WidgetPreset.BOARD)
                                                boardPreview(preview, layout, dark, preset.previewSize)
                                            else LayoutInflater.from(preview).inflate(preset.preview, null)
                                            view.apply {
                                                importantForAccessibility = View.IMPORTANT_FOR_ACCESSIBILITY_NO_HIDE_DESCENDANTS
                                            }
                                        },
                                    )
                                }
                                if (preset == WidgetPreset.BOARD) {
                                    Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                                        Text(textContext.getString(R.string.board_layout), style = MaterialTheme.typography.titleMedium)
                                        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth()) {
                                            BoardLayout.entries.forEachIndexed { index, choice ->
                                                SegmentedButton(selected = layout == choice, onClick = hapticClick { layout = choice },
                                                    shape = SegmentedButtonDefaults.itemShape(index, BoardLayout.entries.size),
                                                    modifier = Modifier.testTag("board_layout_$choice")) {
                                                    Text(textContext.getString(choice.label))
                                                }
                                            }
                                        }
                                    }
                                }
                                Surface(shape = MaterialTheme.shapes.extraLarge, color = MaterialTheme.colorScheme.surfaceContainerLow) {
                                    Column(Modifier.selectableGroup().padding(vertical = 8.dp)) {
                                        modes.forEachIndexed { index, choice ->
                                            Row(Modifier.fillMaxWidth().heightIn(min = 56.dp)
                                                .selectable(selected = mode == choice, role = Role.RadioButton, onClick = hapticClick { mode = choice })
                                                .testTag("widget_theme_$choice").padding(horizontal = 16.dp, vertical = 8.dp),
                                                verticalAlignment = Alignment.CenterVertically,
                                                horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                                                RadioButton(selected = mode == choice, onClick = null, modifier = alignByVisualCenter())
                                                VisualCenterText(textContext.getString(labels[index]), style = MaterialTheme.typography.bodyLarge,
                                                    modifier = alignByVisualCenter())
                                            }
                                        }
                                    }
                                }
                                Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.End)) {
                                    TextButton(onClick = hapticClick { finish() }, modifier = alignByVisualCenter(Modifier.testTag("widget_configuration_cancel"))) {
                                        VisualCenterText(text.t("取消", "Cancel"))
                                    }
                                    Button(onClick = hapticClick {
                                        preferences.edit().apply {
                                            putString("theme:$id", mode)
                                            if (preset == WidgetPreset.BOARD) putString("board:$id", layout.name)
                                        }.apply()
                                        CourseWidgets.update(this@WidgetConfigurationActivity, id, repository.state.value, repository.holidays.value)
                                        setResult(RESULT_OK, Intent().putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id))
                                        finish()
                                    }, modifier = alignByVisualCenter(Modifier.testTag("widget_configuration_save"))) {
                                        VisualCenterText(textContext.getString(R.string.platform_save))
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}

internal object PlatformText {
    fun context(context: Context, language: Language): Context {
        val locale = when (language) {
            Language.ZH_CN -> Locale.SIMPLIFIED_CHINESE
            Language.ZH_TW -> Locale.TRADITIONAL_CHINESE
            Language.EN -> Locale.ENGLISH
            Language.SYSTEM -> context.resources.configuration.locales[0].takeIf { it.language in setOf("zh", "en") } ?: Locale.ENGLISH
        }
        return context.createConfigurationContext(Configuration(context.resources.configuration).apply { setLocale(locale) })
    }
}
