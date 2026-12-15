package cn.crid.next.platform

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Color
import android.os.Build
import android.os.Bundle
import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.widget.RemoteViews
import androidx.annotation.LayoutRes
import androidx.core.os.BundleCompat
import cn.crid.next.R
import cn.crid.next.core.AppState
import cn.crid.next.core.HolidayCalendar
import cn.crid.next.core.Occurrence
import cn.crid.next.core.OccurrenceStatus
import cn.crid.next.core.ScheduleEngine
import cn.crid.next.core.courseLocationSpacing
import cn.crid.next.core.courseNameSpacing
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import kotlin.math.roundToInt

/** Separate launcher entries let users choose a size before placing the widget.
 * Keep the two original component names so existing placements keep their IDs. */
internal enum class WidgetPreset(
    val provider: Class<out CourseWidgetProvider>, @get:LayoutRes val preview: Int, val previewSize: SizeF,
) {
    STRIP(NextStripWidgetProvider::class.java, R.layout.widget_next_strip, SizeF(304f, 68f)),
    NEXT(NextWidgetProvider::class.java, R.layout.widget_next_card, SizeF(168f, 168f)),
    TODAY(TodayWidgetProvider::class.java, R.layout.widget_preview_today, SizeF(176f, 176f)),
    AGENDA(DayListWidgetProvider::class.java, R.layout.widget_preview_agenda, SizeF(304f, 210f)),
    GLANCE(WeekGlanceWidgetProvider::class.java, R.layout.widget_preview_glance, SizeF(304f, 128f)),
    BOARD(WeekBoardWidgetProvider::class.java, R.layout.widget_preview_board, SizeF(304f, 300f)),
    WEEK(WeekWidgetProvider::class.java, R.layout.widget_preview_week, SizeF(288f, 300f));

    companion object {
        fun forComponent(component: ComponentName): WidgetPreset? =
            entries.firstOrNull { it.provider.name == component.className }
    }

    fun sizes(options: Bundle, fontScale: Float): List<SizeF> {
        if (this == TODAY || this == WEEK) return CourseWidgets.responsiveSizes(options, this == WEEK, fontScale)
        val offered = BundleCompat.getParcelableArrayList(options, AppWidgetManager.OPTION_APPWIDGET_SIZES, SizeF::class.java)
            .orEmpty().filter { it.width.isFinite() && it.height.isFinite() && it.width > 0 && it.height > 0 }
            .distinct().sortedBy { it.width * it.height }
        if (offered.isEmpty()) {
            // Some launchers send an all-zero options bundle before the first resize.
            val w = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH).takeIf { it > 0 } ?: previewSize.width.toInt()
            val h = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT).takeIf { it > 0 } ?: previewSize.height.toInt()
            val maxW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, w).coerceAtLeast(w)
            val maxH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, h).coerceAtLeast(h)
            return listOf(SizeF(w.toFloat(), maxH.toFloat()), SizeF(maxW.toFloat(), h.toFloat())).distinct()
        }
        // Preserve phone, landscape and unfolded shapes without sending dozens
        // of copies of a seven-column board through the launcher transaction.
        if (offered.size <= 6) return offered
        val keys = linkedSetOf(offered.first(), offered.last(), offered.minBy { it.width }, offered.minBy { it.height })
        offered.firstOrNull { it.width >= columnThreshold(fontScale) }?.let(keys::add)
        for (i in 1..5) if (keys.size < 6) keys += offered[i * offered.lastIndex / 6]
        return keys.toList()
    }

    fun render(
        context: Context, localized: Context, id: Int, size: SizeF, state: AppState,
        holidays: HolidayCalendar, now: LocalDateTime, schedule: WidgetSchedule, palette: CourseWidgets.Palette,
    ): RemoteViews {
        if (this == TODAY || this == WEEK) return CourseWidgets.layout(context, localized, id, this == WEEK, size,
            state, holidays, palette.dark, now.toLocalDate(), now.toLocalTime(), schedule, palette)
        val view = WidgetDigest(context, localized, id, size, state, now, schedule, palette)
        return when (this) {
            STRIP, NEXT -> view.next()
            AGENDA -> view.agenda()
            GLANCE, BOARD -> view.week(this == BOARD)
        }
    }
}

private fun columnThreshold(scale: Float) = 560f * scale.coerceIn(1f, 1.6f)

/** Each row occupies a complete slot. The scrolling Today and Week variants
 * remain available when a user prefers a full list over a bounded overview. */
private class WidgetDigest(
    private val context: Context,
    private val strings: Context,
    private val id: Int,
    size: SizeF,
    private val state: AppState,
    now: LocalDateTime,
    private val schedule: WidgetSchedule,
    private val palette: CourseWidgets.Palette,
) {
    private val width = size.width
    private val height = size.height
    private val scale = context.resources.configuration.fontScale.coerceIn(1f, 2f)
    private val locale = strings.resources.configuration.locales[0]
    private val today = now.toLocalDate()
    private val time = now.toLocalTime()
    private val offset = if (width < 280 || height < 140) 10 else 14
    private val shortDate = DateTimeFormatter.ofPattern("M/d", locale)
    private val dayDate = DateTimeFormatter.ofPattern("M/d EEE", locale)
    private val current = schedule.at(today, time)
    private val ready = state.semester != null && state.plan != null

    private fun dp(value: Int) = (value * context.resources.displayMetrics.density).roundToInt()
    // Respect system font scaling up to the physical space for one complete
    // line. Android 14+ scales different font sizes by different factors.
    private fun fitSp(preferred: Float, roomDp: Float): Float {
        val metrics = context.resources.displayMetrics
        val pixels = roomDp.coerceAtLeast(1f) * metrics.density
        if (TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, preferred, metrics) <= pixels) return preferred
        return if (Build.VERSION.SDK_INT >= 34) TypedValue.deriveDimension(TypedValue.COMPLEX_UNIT_SP, pixels, metrics)
            else roomDp.coerceAtLeast(1f) / scale
    }
    private fun views(@LayoutRes layout: Int) = RemoteViews(context.packageName, layout)
    private fun link(date: LocalDate, route: String = "today") =
        CourseWidgets.openPendingIntent(context, id, if (ready) route else "plans", date)
    private fun setup() = strings.getString(if (state.semester == null) R.string.platform_no_semester else R.string.platform_no_plan)
    private fun RemoteViews.show(view: Int, visible: Boolean) =
        setViewVisibility(view, if (visible) View.VISIBLE else View.GONE)
    private fun RemoteViews.fill(view: Int, color: Int) =
        setColorStateList(view, "setBackgroundTintList", ColorStateList.valueOf(color))
    private fun RemoteViews.label(view: Int, value: String, color: Int, size: Float) {
        setTextViewText(view, value)
        setTextColor(view, color)
        setTextViewTextSize(view, TypedValue.COMPLEX_UNIT_SP, size)
    }

    private fun RemoteViews.mark(view: Int, course: Occurrence?, color: Int) {
        val exam = course?.course?.isExam == true
        val marked = exam || course?.statuses?.contains(OccurrenceStatus.MAKEUP) == true
        show(view, marked)
        if (marked) {
            setImageViewResource(view, if (exam) R.drawable.ms_edit_document else R.drawable.ms_event_upcoming)
            setColorStateList(view, "setImageTintList", ColorStateList.valueOf(color))
        }
    }

    private fun description(course: Occurrence) = listOfNotNull(
        when {
            course.course.isExam -> strings.getString(R.string.platform_widget_exam)
            OccurrenceStatus.MAKEUP in course.statuses -> strings.getString(R.string.platform_widget_makeup)
            else -> null
        },
        course.course.name.take(240), "${course.start}–${course.end}", course.lesson.location.take(160).takeIf { it.isNotBlank() }
    ).joinToString(", ")

    fun next(): RemoteViews {
        val strip = height < 100 || width >= height * 1.8f
        val roomy = strip && height >= 92 * scale && width >= 256 * scale
        val item = if (ready) schedule.nextClass(today, time) else null
        val active = item != null && current.contains(item)
        val colors = item?.let { palette.course(it, active) }
        val ink = colors?.content ?: palette.foreground
        val target = item?.date ?: today
        val root = views(if (strip) R.layout.widget_next_strip else R.layout.widget_next_card)
        with(root) {
            fill(R.id.next_root, colors?.fill ?: palette.background)
            setOnClickPendingIntent(R.id.next_root, link(target))
            val edge = if (strip) (if (height < 60f) 4 else 6) else offset
            val inside = (height - 2 * edge).coerceAtLeast(36f)
            val horizontal = if (roomy) 20 else offset
            setViewPadding(R.id.next_root, dp(horizontal), dp(edge), dp(horizontal), dp(edge))
            if (strip) {
                setViewPadding(R.id.next_when, 0, 0, dp(if (roomy) 6 else 0), 0)
                setViewPadding(R.id.next_time, 0, dp(if (roomy) 2 else 0), 0, 0)
                setViewPadding(R.id.next_room, 0, dp(if (roomy) 4 else 0), 0, 0)
            }
            show(R.id.next_when, item != null)
            show(R.id.next_time, item != null)
            mark(R.id.next_mark, item, ink)
            if (item == null) {
                val message = if (ready) strings.getString(R.string.widget_no_upcoming) else setup()
                label(R.id.next_name, message, ink, fitSp(if (strip) 13f else 15f, inside * .69f))
                setInt(R.id.next_name, "setMaxLines", (inside / (22 * scale)).toInt().coerceIn(1, 3))
                show(R.id.next_room, false)
                setContentDescription(R.id.next_root, message)
                return root
            }
            val tight = width < 145 * scale || strip && width < 238 * scale
            val status = when {
                active -> strings.getString(if (item.course.isExam) R.string.platform_widget_exam_now else R.string.platform_class_now)
                target == today -> strings.getString(R.string.platform_class_next)
                target == today.plusDays(1) && !(tight && locale.language == "en") -> strings.getString(R.string.widget_tomorrow)
                else -> target.format(shortDate)
            }
            val single = strip && height < 50f * scale
            val small = width < 146f * scale || height < 142f * scale
            val showRoom = item.lesson.location.isNotBlank() && !single &&
                (strip && height >= 51f * scale || !strip && height >= 125f * scale)
            val range = strip && width >= (if (roomy) 440 else 350) * scale
            val stamp = if (range) "${item.start}–${item.end}" else item.start.toString()
            val symbolWidth = if (item.course.isExam || OccurrenceStatus.MAKEUP in item.statuses) 22 else 0
            val dateSize = if (strip) minOf(inside * .30f, width * .068f)
                else minOf(inside * .19f, (width - horizontal * 2 - symbolWidth) / 5f)
            val clockSize = if (strip) minOf(inside * .42f, width * .114f) else minOf(inside * .25f, (width - 2 * offset) / 3.1f)
            val nameSize = if (strip) minOf(inside * .54f, width * .10f) else inside * .215f
            label(R.id.next_status, status, ink, fitSp(if (roomy) 13f else if (strip) 11f else 12f, dateSize))
            label(R.id.next_time, stamp, ink, fitSp(when {
                roomy -> if (range) 21f else 27f
                range -> 15f
                strip || small -> 17f
                else -> 27f
            }, clockSize))
            // Always disambiguate a future date, even if the room has to go.
            show(R.id.next_status, !single || target != today || active)
            val nameSp = when {
                roomy -> 21f
                strip && height >= 62f * scale || !strip && !small -> 17f
                else -> 14f
            }
            label(R.id.next_name, courseNameSpacing(item.course.name).take(240), ink, fitSp(nameSp, nameSize))
            val canWrap = if (strip) inside >= 71 * scale else inside >= (if (showRoom) 130 else 106) * scale
            setInt(R.id.next_name, "setMaxLines", if (canWrap) 2 else 1)
            show(R.id.next_room, showRoom)
            label(R.id.next_room, courseLocationSpacing(item.lesson.location).take(160), ink, if (roomy) 14f else 12f)
            setContentDescription(R.id.next_root, "${target.format(dayDate)}, $status, ${description(item)}")
        }
        return root
    }

    private fun panel(heading: String, subtitle: String, weekly: Boolean): RemoteViews =
        views(R.layout.widget_digest).apply {
            fill(R.id.digest_root, palette.background)
            setOnClickPendingIntent(R.id.digest_root, link(today, if (weekly) "timetable" else "today"))
            setViewPadding(R.id.digest_root, dp(offset), dp(offset), dp(offset), dp(offset))
            val showHeading = height >= 108f * scale
            show(R.id.digest_heading, showHeading)
            setViewPadding(R.id.digest_heading, 0, 0, 0, dp(if (height < 155) 5 else 9))
            label(R.id.digest_title, heading, palette.accent, if (width >= 300 * scale) 18f else 15f)
            label(R.id.digest_subtitle, subtitle, palette.secondary, 12f)
            show(R.id.digest_subtitle, ready && width >= 218f * scale && subtitle.isNotEmpty())
            removeAllViews(R.id.digest_content)
            show(R.id.digest_message, false)
            show(R.id.digest_content, true)
        }

    private fun message(panel: RemoteViews, message: String): RemoteViews = panel.apply {
        show(R.id.digest_content, false)
        show(R.id.digest_message, true)
        label(R.id.digest_message, message, palette.foreground, if (height >= 145) 16f else 13f)
        setContentDescription(R.id.digest_message, message)
    }

    private fun events(count: Int) = strings.resources.getQuantityString(R.plurals.platform_widget_events, count, count)

    private fun more(count: Int) = strings.resources.getQuantityString(R.plurals.widget_more_count, count, count)

    fun agenda(): RemoteViews {
        val courses = schedule.courses(today).filter { it.isActual }
        val remaining = current.remaining
        val space = height - offset * 2 - if (height >= 108f * scale) 34 * scale else 0f
        val limit = (space / (50 * scale)).toInt().coerceIn(1, 7)
        val shown = remaining.take(limit)
        val note = if (remaining.size > limit) more(remaining.size - limit)
            else events(remaining.size)
        val panel = panel(today.format(dayDate), if (remaining.isEmpty()) "" else note, false)
        if (!ready) return message(panel, setup())
        if (remaining.isEmpty()) {
            val empty = when {
                courses.isEmpty() -> R.string.platform_no_today_classes
                courses.any { it.course.isExam } -> R.string.platform_events_finished
                else -> R.string.platform_classes_finished
            }
            return message(panel, strings.getString(empty))
        }
        val rows = views(R.layout.widget_digest_rows)
        val rowHeight = space / shown.size
        for (item in shown) {
            // Stack the clock above the name when two columns would leave
            // less than a word for the course, especially at 200% text.
            val narrow = width - 2 * offset < 130 * scale
            val child = if (narrow) {
                slot(item, room = rowHeight >= 70 * scale, lines = 1, stacked = true)
            } else row(today, item, 0, weekly = false, details = rowHeight >= 46 * scale)
            rows.addView(R.id.digest_items, child)
        }
        panel.addView(R.id.digest_content, rows)
        return panel
    }

    fun week(board: Boolean): RemoteViews {
        val start = ScheduleEngine.weekStart(today, state.settings.weekStartsSunday)
        val range = "${start.format(shortDate)}–${start.plusDays(6).format(shortDate)}"
        val number = state.semester?.let { ScheduleEngine.weekNumber(it, today, state.settings.weekStartsSunday) }
        val panel = panel(number?.let { strings.getString(R.string.widget_week_number, it) } ?: strings.getString(R.string.platform_week),
            range, true)
        if (!ready) return message(panel, setup())
        val space = height - 2 * offset - if (height >= 108f * scale) 34f * scale else 0f
        val wide = board && width >= columnThreshold(scale) && space >= 144f * scale
        val rows = board && !wide && space >= 7 * (19f * scale + 4f)
        val items = views(if (rows) R.layout.widget_digest_rows else R.layout.widget_digest_days)
        val days = (0L..6L).associate { i ->
            val date = start.plusDays(i)
            date to schedule.courses(date).filter { it.isActual }
        }
        // On a tablet, align simultaneous starts across all seven columns. A
        // missing meeting reserves its slot instead of stretching other cards.
        val slots = if (wide) ((space - 78 * scale) / (61 * scale)).toInt().coerceIn(1, 5) else 0
        val sharedStarts = if (wide && days.values.all { list -> list.distinctBy { it.start }.size == list.size }) {
            days.values.flatten().map { it.start }.distinct().sorted().takeIf { it.size <= slots }
        } else null
        for ((date, courses) in days) {
            val child = if (rows) {
                val item = if (date == today) current.focus(1).firstOrNull() ?: courses.firstOrNull()
                    else courses.firstOrNull()
                row(date, item, (courses.size - 1).coerceAtLeast(0), weekly = true, details = space / 7 >= 46 * scale)
            } else day(date, courses, space, slots, sharedStarts)
            items.addView(R.id.digest_items, child)
        }
        panel.addView(R.id.digest_content, items)
        return panel
    }

    private fun row(date: LocalDate, item: Occurrence?, extra: Int, weekly: Boolean, details: Boolean): RemoteViews =
        views(R.layout.widget_digest_row).apply {
            val live = item != null && current.contains(item)
            val colors = item?.let { palette.course(it, live) }
            val highlight = weekly && date == today
            val ink = if (highlight) palette.todayText else colors?.content ?: palette.secondary
            val day = date.format(DateTimeFormatter.ofPattern(if (width < 302f * scale) "EEE" else "EEE d", locale))
            fill(R.id.digest_row, when {
                highlight -> palette.todayFill
                else -> colors?.fill ?: Color.TRANSPARENT
            })
            setOnClickPendingIntent(R.id.digest_row, link(date))
            show(R.id.digest_weekday, weekly)
            label(R.id.digest_weekday, day, ink, 12f)
            val showTime = !weekly || width >= 230 * scale
            show(R.id.digest_time_group, showTime)
            setViewLayoutWidth(R.id.digest_time_group,
                if (weekly && width < 280f) 46f else 57f * scale, TypedValue.COMPLEX_UNIT_DIP)
            label(R.id.digest_time, item?.start?.toString().orEmpty(), ink, if (weekly) 12f else 15f)
            show(R.id.digest_end, details && item != null)
            label(R.id.digest_end, item?.end?.toString().orEmpty(), ink, 12f)
            val title = item?.let { courseNameSpacing(it.course.name).take(180) } ?: strings.getString(R.string.platform_widget_day_off)
            label(R.id.digest_course, title, ink, if (weekly) 13f else 15f)
            show(R.id.digest_room, details && !item?.lesson?.location.isNullOrBlank())
            label(R.id.digest_room, item?.let { courseLocationSpacing(it.lesson.location).take(120) }.orEmpty(), ink, 12f)
            mark(R.id.digest_mark, item, ink)
            show(R.id.digest_more, extra > 0)
            label(R.id.digest_more, "+$extra", ink, 11f)
            setContentDescription(R.id.digest_row, listOfNotNull(date.format(dayDate), item?.let(::description) ?: title,
                if (extra > 0) more(extra) else null).joinToString(", "))
        }

    private fun day(date: LocalDate, courses: List<Occurrence>, space: Float, slots: Int,
                    sharedStarts: List<LocalTime>?): RemoteViews =
        views(R.layout.widget_digest_day).apply {
            val wide = slots > 0
            val activeDate = date == today
            val ink = if (activeDate) palette.todayText else palette.foreground
            val secondary = if (activeDate) ink else palette.secondary
            val span = (width - offset * 2) / 7
            val label = date.format(DateTimeFormatter.ofPattern(if (span >= 34f * scale) "EEE" else "EEEEE", locale))
            setOnClickPendingIntent(R.id.digest_day, link(date))
            fill(R.id.digest_date_group, if (activeDate) palette.todayFill else Color.TRANSPARENT)
            val pad = if (space >= 74 * scale) dp(6) else 0
            setViewPadding(R.id.digest_date_group, 0, pad, 0, pad)
            val weekdaySize = fitSp(if (span >= 40 * scale) 12f else 11f, span - 5)
            val dateSize = fitSp(if (span >= 37 * scale) 17f else 14f, (span - 4) / 1.4f)
            centered(R.id.digest_day_label, label, secondary, weekdaySize)
            centered(R.id.digest_date, date.dayOfMonth.toString(), ink, dateSize, bold = true)
            show(R.id.digest_date, space >= 58f * scale)
            val count = if (courses.isEmpty()) "—" else if (span >= 34 * scale)
                strings.getString(R.string.widget_short_count, courses.size) else courses.size.toString()
            val countSize = fitSp(11f, (span - 4) / if (courses.size > 9) 1.25f else 1f)
            centered(R.id.digest_count, count, secondary, countSize)
            val visible = if (date != today) courses.take(slots)
                else current.visible(courses, slots)
            setContentDescription(R.id.digest_day,
                (listOf(date.format(dayDate), events(courses.size)) + visible.map(::description)).joinToString(", "))
            show(R.id.digest_column, wide)
            removeAllViews(R.id.digest_column)
            if (wide) {
                val showRoom = (space - 78 * scale) / slots >= 82 * scale
                for (position in 0 until slots) {
                    val item = if (sharedStarts == null) visible.getOrNull(position)
                        else visible.firstOrNull { it.start == sharedStarts.getOrNull(position) }
                    if (item == null) {
                        addView(R.id.digest_column, views(R.layout.widget_digest_space))
                        continue
                    }
                    addView(R.id.digest_column, slot(item, showRoom, lines = 2))
                }
            }
        }

    private fun RemoteViews.centered(view: Int, value: String, color: Int, size: Float, bold: Boolean = false) {
        val gap = if (bold) 2 else 0
        setTextColor(view, color)
        setTextViewTextSize(view, TypedValue.COMPLEX_UNIT_SP, size)
        CourseWidgets.setCenteredDayLabel(this, context, view, value, size, top = gap, bold = bold, bottom = gap)
    }

    private fun slot(item: Occurrence, room: Boolean, lines: Int, stacked: Boolean = false): RemoteViews =
        views(R.layout.widget_digest_slot).apply {
            val colors = palette.course(item, current.contains(item))
            fill(R.id.digest_slot, colors.fill)
            mark(R.id.digest_mark, item, colors.content)
            val range = if (stacked && width - 2 * offset >= 108 * scale) "${item.start}–${item.end}" else item.start.toString()
            label(R.id.digest_time, range, colors.content, if (stacked) 12f else 11f)
            label(R.id.digest_course, courseNameSpacing(item.course.name).take(100), colors.content, if (stacked) 15f else 13f)
            setInt(R.id.digest_course, "setMaxLines", lines)
            label(R.id.digest_room, courseLocationSpacing(item.lesson.location).take(64), colors.content, 11f)
            show(R.id.digest_room, room && item.lesson.location.isNotBlank())
            if (stacked) {
                setViewPadding(R.id.digest_slot, dp(10), 0, dp(10), 0)
                setOnClickPendingIntent(R.id.digest_slot, link(item.date))
                setContentDescription(R.id.digest_slot, description(item))
            }
        }
}
