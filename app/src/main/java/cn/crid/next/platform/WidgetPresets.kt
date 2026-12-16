package cn.crid.next.platform

import android.appwidget.AppWidgetManager
import android.content.ComponentName
import android.content.Context
import android.content.res.ColorStateList
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Typeface
import android.graphics.text.LineBreaker
import android.os.Build
import android.os.Bundle
import android.text.StaticLayout
import android.text.TextPaint
import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.view.ViewGroup
import android.widget.RemoteViews
import androidx.annotation.LayoutRes
import androidx.core.os.BundleCompat
import cn.crid.next.R
import cn.crid.next.core.AppState
import cn.crid.next.core.Course
import cn.crid.next.core.CourseSwatch
import cn.crid.next.core.Lesson
import cn.crid.next.core.Plan
import cn.crid.next.core.Semester
import cn.crid.next.core.Settings
import cn.crid.next.core.HolidayCalendar
import cn.crid.next.core.Occurrence
import cn.crid.next.core.OccurrenceStatus
import cn.crid.next.core.ScheduleEngine
import cn.crid.next.core.courseLocationSpacing
import cn.crid.next.core.courseNameSpacing
import cn.crid.next.core.timeBands
import java.time.LocalDate
import java.time.LocalDateTime
import java.time.LocalTime
import java.time.format.DateTimeFormatter
import kotlin.math.roundToInt

internal fun String.widgetExcerpt(limit: Int): String {
    if (length <= limit) return this
    val end = if (this[limit - 2].isHighSurrogate()) limit - 2 else limit - 1
    return take(end).trimEnd() + "…"
}

/** The launcher measures TextViews with the user's font scale, including the
 * nonlinear scaling on recent Android versions. Only fit empty-state messages
 * when their actual lines exceed the available space. */
internal fun widgetMessageSize(context: Context, text: String, width: Float, height: Float,
                              preferred: Float, maxLines: Int = Int.MAX_VALUE, bold: Boolean = false): Float {
    val metrics = context.resources.displayMetrics
    val paint = TextPaint(Paint.ANTI_ALIAS_FLAG).apply {
        typeface = if (bold) Typeface.DEFAULT_BOLD else Typeface.DEFAULT
    }
    // Edge padding is rounded separately by RemoteViews on fractional-density screens.
    val pixels = ((width * metrics.density).toInt() - 2).coerceAtLeast(1)
    fun fits(sp: Float): Boolean {
        paint.textSize = TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_SP, sp, metrics)
        val label = StaticLayout.Builder.obtain(text, 0, text.length, paint, pixels)
            .setBreakStrategy(LineBreaker.BREAK_STRATEGY_HIGH_QUALITY)
            .setIncludePad(false).setUseLineSpacingFromFallbacks(true).build()
        return label.height <= height * metrics.density && label.lineCount <= maxLines
    }
    if (fits(preferred)) return preferred
    var low = 9f / context.resources.configuration.fontScale.coerceIn(1f, 2f)
    var high = preferred
    repeat(5) {
        val mid = (low + high) / 2
        if (fits(mid)) low = mid else high = mid
    }
    return low
}

/** Separate launcher entries let users choose a size before placing the widget.
 * Keep the two original component names so existing placements keep their IDs. */
internal enum class WidgetPreset(
    val provider: Class<out CourseWidgetProvider>, @get:LayoutRes val preview: Int, val previewSize: SizeF,
) {
    STRIP(NextStripWidgetProvider::class.java, R.layout.widget_next_mini, SizeF(164f, 72f)),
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
        return widgetHostSizes(options, previewSize).representativeSizes()
    }

    fun render(
        context: Context, localized: Context, id: Int, size: SizeF, state: AppState,
        holidays: HolidayCalendar, now: LocalDateTime, schedule: WidgetSchedule, palette: CourseWidgets.Palette,
        boardLayout: BoardLayout = BoardLayout.AUTO,
    ): RemoteViews {
        if (this == TODAY || this == WEEK) return CourseWidgets.layout(context, localized, id, this == WEEK, size,
            state, holidays, palette.dark, now.toLocalDate(), now.toLocalTime(), schedule, palette)
        val view = WidgetDigest(context, localized, id, size, state, now, schedule, palette)
        return when (this) {
            STRIP, NEXT -> view.next()
            AGENDA -> view.agenda()
            GLANCE, BOARD -> view.week(this == BOARD, boardLayout)
        }
    }
}

/** Launchers supply exact dp sizes per orientation, or just the two pairs
 * of bounds. A zero-size update while placing a widget has no usable shape. */
internal fun widgetHostSizes(options: Bundle, fallback: SizeF): List<SizeF> {
    val offered = BundleCompat.getParcelableArrayList(options, AppWidgetManager.OPTION_APPWIDGET_SIZES, SizeF::class.java)
        .orEmpty().filter { it.width.isFinite() && it.height.isFinite() && it.width > 0 && it.height > 0 }
        .distinct().sortedBy { it.width * it.height }
    if (offered.isNotEmpty()) return offered
    val w = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH).takeIf { it > 0 } ?: fallback.width.toInt()
    val h = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT).takeIf { it > 0 } ?: fallback.height.toInt()
    val maxW = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_WIDTH, w).coerceAtLeast(w)
    val maxH = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MAX_HEIGHT, h).coerceAtLeast(h)
    return listOf(SizeF(w.toFloat(), maxH.toFloat()), SizeF(maxW.toFloat(), h.toFloat())).distinct()
}

/** Keep a short, wide landscape variant even when its area is the same as
 * the portrait one. Bound the number of copies sent to the launcher. */
internal fun List<SizeF>.representativeSizes(): List<SizeF> {
    if (size <= 6) return this
    val kept = linkedSetOf(first(), last(), minBy { it.width }, minBy { it.height },
        maxBy { it.width }, maxBy { it.height })
    while (kept.size < 6) {
        // Fill in the biggest uncovered change in either dimension.
        kept += filterNot(kept::contains).maxBy { candidate ->
            kept.minOf { size -> maxOf(
                maxOf(candidate.width, size.width) / minOf(candidate.width, size.width),
                maxOf(candidate.height, size.height) / minOf(candidate.height, size.height)) }
        }
    }
    return kept.toList()
}

internal enum class BoardLayout(val label: Int) {
    AUTO(R.string.board_auto), ROWS(R.string.board_rows), COLUMNS(R.string.board_columns);

    companion object {
        fun saved(value: String?) = entries.firstOrNull { it.name == value } ?: AUTO
    }
}

/** Use the same layout engine in the editor, with localized, fictional courses. */
internal fun boardPreview(context: Context, layout: BoardLayout, dark: Boolean, size: SizeF): View {
    val start = LocalDate.of(2026, 9, 7)
    val semester = Semester("term", "", start.toString(), start.plusDays(6).toString(), 1, emptyList())
    val names = listOf(R.string.preview_math, R.string.preview_studio, R.string.preview_seminar)
    val times = listOf("08:00" to "09:40", "10:00" to "11:40", "14:00" to "15:40")
    val courses = listOf(2, 3, 2, 1, 3, 1, 0).flatMapIndexed { day, count ->
        List(count) { i ->
            Course(name = context.getString(names[(day + i) % names.size]), lessons = listOf(Lesson(
                date = start.plusDays(day.toLong()).toString(), startTime = times[i].first, endTime = times[i].second)))
        }
    }
    val plan = Plan("plan", semester.id, "", courses)
    val state = AppState(listOf(semester), listOf(plan), semester.id, plan.id, Settings(holidaysEnabled = false))
    val holidays = HolidayCalendar()
    val remote = WidgetPreset.BOARD.render(context, context, AppWidgetManager.INVALID_APPWIDGET_ID, size,
        state, holidays, start.plusDays(2).atTime(10, 30), WidgetSchedule(state, holidays), CourseWidgets.Palette(context, dark), layout)
    return remote.apply(context, null).apply {
        fun disableLinks(node: View) {
            node.setOnClickListener(null)
            node.isClickable = false
            if (node is ViewGroup) for (i in 0 until node.childCount) disableLinks(node.getChildAt(i))
        }
        disableLinks(this)
    }
}

// Each column needs room for a time, a legible name and an optional event mark.
// Reserve 14 dp on each side and 4 dp between neighboring columns.
internal fun agendaColumns(width: Float, scale: Float): Int =
    ((width - 28 + 4) / (170 * scale.coerceAtLeast(1f) + 4)).toInt().coerceIn(1, 3)

/** Each row occupies a complete slot. The scrolling Today and Week variants
 * remain available when a user prefers a full list over a bounded overview. */
internal class WidgetDigest(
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
    private val offset = when {
        width < 172 || height < 86 -> 8
        width < 280 || height < 140 -> 10
        else -> 14
    }
    private val innerWidth = width - 2 * offset
    private val heading = height >= 108f * scale && width >= 122f * scale
    private val rowSpace = height - offset * 2 - if (heading) 34 * scale else 0f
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
        course.course.name.widgetExcerpt(120), "${course.start}–${course.end}", course.lesson.location.widgetExcerpt(72).takeIf { it.isNotBlank() }
    ).joinToString(", ")

    private fun emptyToday(): String {
        if (!ready) return setup()
        val courses = schedule.courses(today).filter { it.isActual }
        return strings.getString(when {
            courses.isEmpty() -> R.string.platform_no_today_classes
            courses.any { it.course.isExam } -> R.string.platform_events_finished
            else -> R.string.platform_classes_finished
        })
    }

    /** Stay on today's schedule at every size, even when borrowing a compact
     * next-class layout. A tall but narrow slot still has room for an agenda. */
    fun today(): RemoteViews =
        if (height >= 160 * scale || agendaColumns(width, scale) > 1) agenda() else next(sameDay = true)

    fun next(sameDay: Boolean = false): RemoteViews {
        val item = when {
            !ready -> null
            sameDay -> current.focus(1).firstOrNull()
            else -> schedule.nextClass(today, time)
        }
        val empty = if (item == null) {
            if (sameDay) emptyToday() else if (!ready) setup() else strings.getString(R.string.widget_no_upcoming)
        } else null
        if (height < 100f && width < 190f * scale.coerceAtMost(1.25f)) return mini(item, empty)
        val landscape = height >= 104f && width >= 236f && width >= height * 1.30f
        val strip = !landscape && (height < 100f || width >= height * 1.8f)
        val root = views(when {
            landscape -> R.layout.widget_next_landscape
            strip -> R.layout.widget_next_strip
            else -> R.layout.widget_next_card
        })
        val active = item != null && current.contains(item)
        val target = item?.date ?: today
        val edge = when {
            landscape -> (height * .07f).roundToInt().coerceIn(8, 18)
            strip -> if (height < 60f) 4 else 6
            width >= 142f && height >= 148f -> 16
            else -> offset
        }
        val inside = (height - 2 * edge).coerceAtLeast(34f)
        val across = width - edge * 2
        with(root) {
            setOnClickPendingIntent(R.id.next_root, link(target))
            setViewPadding(R.id.next_root, dp(edge), dp(edge), dp(if (strip) 14 else edge), dp(edge))
            show(R.id.next_when, item != null)
            show(R.id.next_time, item != null)
            show(R.id.next_status, item != null)
            if (landscape) {
                show(R.id.next_place, item != null)
                show(R.id.next_date, item != null)
            }
            if (item == null) {
                fill(R.id.next_root, palette.background)
                if (landscape) fill(R.id.next_details, Color.TRANSPARENT)
                val message = requireNotNull(empty)
                label(R.id.next_name, message, palette.foreground, widgetMessageSize(context, message,
                    across - if (landscape) 40 else 12, inside - 6, if (strip) 14f else 17f, 3, bold = true))
                setViewPadding(R.id.next_name, 0, 0, 0, 0)
                setInt(R.id.next_name, "setMaxLines", 3)
                setInt(R.id.next_name, "setGravity", android.view.Gravity.CENTER)
                show(R.id.next_room, false)
                show(R.id.next_mark, false)
                setContentDescription(R.id.next_root, message)
                return root
            }
            val status = when {
                active -> strings.getString(if (item.course.isExam) R.string.platform_widget_exam_now else R.string.platform_class_now)
                target == today -> strings.getString(R.string.platform_class_next)
                target == today.plusDays(1) && !(width < 175 * scale && locale.language == "en") -> strings.getString(R.string.widget_tomorrow)
                else -> target.format(shortDate)
            }
            val title = courseNameSpacing(item.course.name).widgetExcerpt(160)
            val room = courseLocationSpacing(item.lesson.location).widgetExcerpt(100)
            val tone = palette.course(item, active)
            val meeting = Meeting(item, title, room, status, tone)
            fill(R.id.next_root, if (landscape) palette.background else tone.fill)
            setInt(R.id.next_name, "setGravity", android.view.Gravity.START or android.view.Gravity.CENTER_VERTICAL)
            setContentDescription(R.id.next_root, "${target.format(dayDate)}, $status, ${description(item)}")
            when {
                landscape -> landscapeMeeting(meeting, inside, across, active)
                strip -> stripMeeting(meeting, inside)
                else -> squareMeeting(meeting, inside, across)
            }
        }
        return root
    }

    private data class Meeting(val item: Occurrence, val title: String, val room: String,
        val status: String, val tone: CourseSwatch)

    private fun RemoteViews.landscapeMeeting(meeting: Meeting, inside: Float, across: Float, active: Boolean) {
        val (item, title, room, status, tone) = meeting
        val ink = tone.content
        val clockWidth = (across * .36f).coerceAtMost(230f)
        val inset = (width * .042f).roundToInt().coerceIn(10, 26)
        val details = across - clockWidth - 4 - inset * 2
        val marked = item.course.isExam || OccurrenceStatus.MAKEUP in item.statuses
        val date = item.date == today && details >= (132f + if (marked) 24 else 0) * scale
        val showPlace = room.isNotEmpty() && inside >= 78
        val showClock = inside >= 104 * scale.coerceAtMost(1.4f)
        val gap = (inside * .05f).roundToInt().coerceIn(3, 12)
        val lines = if (inside >= (if (showPlace) 113f else 86f) * scale.coerceAtMost(1.25f)) 2 else 1
        val large = width >= 390 && inside >= 140
        setViewLayoutWidth(R.id.next_when, clockWidth, TypedValue.COMPLEX_UNIT_DIP)
        setViewPadding(R.id.next_details, dp(inset), 0, dp(inset), 0)
        fill(R.id.next_when, if (active) tone.fill else palette.todayFill)
        fill(R.id.next_details, if (active) palette.tonal else tone.fill)
        val clockInk = if (active) ink else palette.todayText
        val titleInk = if (active) palette.onTonal else ink
        show(R.id.next_clock, showClock)
        tintIcon(R.id.next_clock, clockInk)
        val timeSp = fitSp(if (large) 36f else 30f, minOf(clockWidth / 3.15f,
            (inside - if (showClock) 34 else 10) * .45f))
        label(R.id.next_time, item.start.toString(), clockInk, timeSp)
        label(R.id.next_end, "– ${item.end}", clockInk,
            fitSp(if (large) 18f else 15f, minOf(clockWidth / 4.1f, inside * .18f)))
        mark(R.id.next_mark, item, titleInk)
        label(R.id.next_status, status, titleInk, fitSp(13f, minOf(inside * .15f,
            (details - if (marked) 20 else 0) / 5.7f)))
        show(R.id.next_date, date)
        if (date) label(R.id.next_date, item.date.format(shortDate), titleInk, fitSp(12f, inside * .14f))
        setViewPadding(R.id.next_name, 0, dp(gap), 0, 0)
        setInt(R.id.next_name, "setMaxLines", lines)
        val nameSpace = inside - 2 * gap - (if (showPlace) 44 else 23)
        label(R.id.next_name, title, titleInk, fitSp(if (large) 26f else 22f,
            minOf(details / 3.5f, nameSpace / (1.36f * lines))))
        show(R.id.next_place, showPlace)
        show(R.id.next_room, showPlace)
        setViewPadding(R.id.next_place, 0, dp(gap), 0, 0)
        tintIcon(R.id.next_pin, titleInk)
        label(R.id.next_room, room, titleInk, fitSp(if (large) 16f else 14f, minOf(inside * .16f, 20f)))
    }

    private fun RemoteViews.stripMeeting(meeting: Meeting, inside: Float) {
        val (item, title, room, status, tone) = meeting
        val ink = tone.content
        val timeWidth = (width * .30f).coerceIn(70f, 160f)
        val range = timeWidth >= 113 * scale
        val stamp = if (range) "${item.start}–${item.end}" else item.start.toString()
        fill(R.id.next_when, ink)
        setViewLayoutWidth(R.id.next_when, timeWidth, TypedValue.COMPLEX_UNIT_DIP)
        label(R.id.next_status, status, tone.fill, fitSp(11f, minOf(inside * .30f, (timeWidth - 12) / 5.5f)))
        label(R.id.next_time, stamp, tone.fill, fitSp(if (range) 16f else 20f,
            minOf(inside * .42f, (timeWidth - 10) / if (range) 6.6f else 3.05f)))
        mark(R.id.next_mark, item, ink)
        val showPlace = room.isNotEmpty() && height >= 51 * scale
        show(R.id.next_room, showPlace)
        label(R.id.next_room, room, ink, fitSp(12f, inside * .33f))
        setViewPadding(R.id.next_room, 0, dp(if (height >= 64) 2 else 0), 0, 0)
        setInt(R.id.next_name, "setMaxLines", if (inside >= 77 * scale) 2 else 1)
        label(R.id.next_name, title, ink, fitSp(if (height >= 62) 18f else 15f, minOf(inside * .48f, width * .085f)))
    }

    private fun RemoteViews.squareMeeting(meeting: Meeting, inside: Float, across: Float) {
        val (item, title, room, status, tone) = meeting
        val ink = tone.content
        val roomVisible = room.isNotEmpty() && height >= 125 * scale
        val range = width >= 218 * scale && height >= 142 * scale
        val stamp = if (range) "${item.start}–${item.end}" else item.start.toString()
        val roomy = inside >= 130f && across >= 110f
        val large = inside >= 214 * scale && across >= 210 * scale
        val lines = if (large) 3 else if (inside >= (if (roomVisible) 142 else 118) * scale) 2 else 1
        val gap = if (large) 14 else if (roomy) 7 else 3
        val icon = across >= 100 && inside >= 115
        if (icon) emblem(item, palette.todayFill, palette.todayText) else mark(R.id.next_mark, item, ink)
        val free = across - if (icon || item.course.isExam || OccurrenceStatus.MAKEUP in item.statuses) 30 else 0
        label(R.id.next_status, status, ink, fitSp(13f, minOf(inside * .18f, free / 5.7f)))
        label(R.id.next_time, stamp, ink, fitSp(if (large) 42f else if (range) 24f else if (roomy) 34f else 24f,
            minOf(inside * .25f, across / if (range) 6.65f else 3.05f)))
        setViewPadding(R.id.next_time, 0, dp(gap), 0, 0)
        setViewPadding(R.id.next_name, 0, dp(gap), 0, 0)
        setInt(R.id.next_name, "setMaxLines", lines)
        label(R.id.next_name, title, ink, fitSp(if (large) 24f else if (roomy) 20f else 16f,
            minOf(inside * (if (large) .10f else .19f), across / 3.3f)))
        show(R.id.next_room, roomVisible)
        label(R.id.next_room, room, ink, fitSp(if (large) 17f else 13f, inside * .14f))
    }

    private fun RemoteViews.tintIcon(view: Int, ink: Int) =
        setColorStateList(view, "setImageTintList", ColorStateList.valueOf(ink))

    private fun RemoteViews.emblem(item: Occurrence, background: Int, ink: Int) {
        show(R.id.next_mark, true)
        fill(R.id.next_mark, background)
        setImageViewResource(R.id.next_mark, when {
            item.course.isExam -> R.drawable.ms_edit_document
            OccurrenceStatus.MAKEUP in item.statuses -> R.drawable.ms_event_upcoming
            else -> R.drawable.ms_schedule
        })
        tintIcon(R.id.next_mark, ink)
    }

    private fun mini(item: Occurrence?, empty: String?): RemoteViews =
        views(R.layout.widget_next_mini).apply {
            val colors = item?.let { palette.course(it, current.contains(it)) }
            val ink = colors?.content ?: palette.foreground
            val edge = if (height >= 66) 8 else 4
            val inside = (height - 2 * edge).coerceAtLeast(24f)
            fill(R.id.next_root, colors?.fill ?: palette.background)
            setViewPadding(R.id.next_root, dp(offset), dp(edge), dp(offset), dp(edge))
            setOnClickPendingIntent(R.id.next_root, link(item?.date ?: today))
            val name = item?.let { courseNameSpacing(it.course.name).widgetExcerpt(160) } ?: requireNotNull(empty)
            val hasDate = item != null && item.date != today
            val hasIcon = item != null && width >= (if (hasDate) 156 else 116) && inside >= 34
            val available = innerWidth - if (hasIcon) 40 else 0
            if (hasIcon) emblem(requireNotNull(item), palette.todayFill, palette.todayText) else show(R.id.next_mark, false)
            show(R.id.next_time, item != null)
            val tomorrow = hasDate && item.date == today.plusDays(1) &&
                available >= (if (locale.language == "en") 108f else 78f) * scale
            show(R.id.next_status, tomorrow)
            if (tomorrow) label(R.id.next_status, strings.getString(R.string.widget_tomorrow), ink, fitSp(11f, inside * .30f))
            val room = item?.lesson?.location?.takeIf { it.isNotBlank() && inside >= 56 * scale && available >= 86 * scale }
            show(R.id.next_room, room != null)
            if (room != null) label(R.id.next_room, courseLocationSpacing(room).widgetExcerpt(80), ink, 11f)
            val lines = if (item == null) 3 else if (room == null && inside >= 67 * scale) 2 else 1
            val nameSize = if (item == null) widgetMessageSize(context, name, innerWidth, inside - 1, 14f, lines, bold = true)
                else fitSp(16f, minOf(inside * .38f, available / 3.25f))
            label(R.id.next_name, name, ink, nameSize)
            setInt(R.id.next_name, "setMaxLines", lines)
            if (item == null) {
                setContentDescription(R.id.next_root, name)
                return@apply
            }
            val stamp = if (hasDate && !tomorrow) "${item.date.format(shortDate)}  ${item.start}" else item.start.toString()
            label(R.id.next_time, stamp, ink, fitSp(13f, minOf(inside * .34f, available / if (hasDate) 7.5f else 3.1f)))
            setContentDescription(R.id.next_root, "${item.date.format(dayDate)}, ${description(item)}")
        }

    private fun panel(title: String, subtitle: String, weekly: Boolean): RemoteViews =
        views(R.layout.widget_digest).apply {
            fill(R.id.digest_root, palette.background)
            setOnClickPendingIntent(R.id.digest_root, link(today, if (weekly) "timetable" else "today"))
            setViewPadding(R.id.digest_root, dp(offset), dp(offset), dp(offset), dp(offset))
            show(R.id.digest_heading, heading)
            show(R.id.digest_calendar, width >= 262 * scale)
            tintIcon(R.id.digest_calendar, palette.accent)
            setViewPadding(R.id.digest_heading, 0, 0, 0, dp(if (height < 155) 5 else 9))
            label(R.id.digest_title, title, palette.accent, if (width >= 300 * scale) 18f else 15f)
            label(R.id.digest_subtitle, subtitle, palette.onTonal, 12f)
            fill(R.id.digest_subtitle, palette.tonal)
            show(R.id.digest_subtitle, ready && width >= 218f * scale && subtitle.isNotEmpty())
            removeAllViews(R.id.digest_content)
            show(R.id.digest_message, false)
            show(R.id.digest_content, true)
        }

    private fun message(panel: RemoteViews, message: String): RemoteViews = panel.apply {
        show(R.id.digest_content, false)
        show(R.id.digest_message, true)
        label(R.id.digest_message, message, palette.foreground,
            widgetMessageSize(context, message, innerWidth, rowSpace, if (height >= 145) 16f else 13f, 3))
        setContentDescription(R.id.digest_message, message)
    }

    private fun events(count: Int) = strings.resources.getQuantityString(R.plurals.platform_widget_events, count, count)

    private fun more(count: Int) = strings.resources.getQuantityString(R.plurals.widget_more_count, count, count)

    fun agenda(): RemoteViews {
        // On one-row hosts the meeting itself takes priority over a date header.
        if (rowSpace < 46 * scale) return next(sameDay = true)
        val remaining = current.remaining
        val columns = agendaColumns(width, scale).coerceAtMost(remaining.size.coerceAtLeast(1))
        val compactRows = columns == 1 && innerWidth >= 222 * scale && rowSpace < 145 * scale
        val rowLimit = (rowSpace / ((if (compactRows) 38 else 49) * scale)).toInt().coerceIn(1, 8)
        val groups = agendaRows(remaining, columns, rowLimit)
        val hidden = remaining.size - groups.sumOf { it.size }
        val note = if (hidden > 0) more(hidden) else events(remaining.size)
        val panel = panel(today.format(dayDate), if (remaining.isEmpty()) "" else note, false)
        if (!ready || remaining.isEmpty()) return message(panel, emptyToday())
        val rows = views(R.layout.widget_digest_rows)
        val rowHeight = rowSpace / groups.size
        for (group in groups) {
            // Only create cells that have a class. A lone final item spans the
            // row, and a two-item tail in a three-column agenda shares it equally.
            val band = if (group.size > 1) views(R.layout.widget_digest_group) else null
            val cellWidth = (innerWidth + 4) / group.size - 4
            val stacked = cellWidth < 130 * scale || (columns > 1 || group.size > 1) && rowHeight >= 84 * scale
            group.forEachIndexed { index, course ->
                val cell = if (stacked) agendaCell(course, room = rowHeight >= 70 * scale,
                    lines = if (rowHeight >= 98 * scale) 2 else 1, agendaWidth = cellWidth)
                    else row(today, course, 0, weekly = false, details = rowHeight >= 46 * scale, rowHeight = rowHeight)
                if (band == null) {
                    rows.addView(R.id.digest_items, cell)
                } else {
                    val root = if (stacked) R.id.digest_slot else R.id.digest_row
                    cell.setViewLayoutWidth(root, 0f, TypedValue.COMPLEX_UNIT_DIP)
                    cell.setViewLayoutHeight(root, ViewGroup.LayoutParams.MATCH_PARENT.toFloat(), TypedValue.COMPLEX_UNIT_PX)
                    if (index > 0) cell.setViewLayoutMargin(root, RemoteViews.MARGIN_START, 2f, TypedValue.COMPLEX_UNIT_DIP)
                    if (index < group.lastIndex) cell.setViewLayoutMargin(root, RemoteViews.MARGIN_END, 2f, TypedValue.COMPLEX_UNIT_DIP)
                    band.addView(R.id.digest_group, cell)
                }
            }
            if (band != null) rows.addView(R.id.digest_items, band)
        }
        panel.addView(R.id.digest_content, rows)
        return panel
    }

    // Reserve a row for simultaneous meetings so they never straddle a line
    // break. On a narrow host the header counts anything that didn't fit.
    private fun agendaRows(items: List<Occurrence>, columns: Int, limit: Int): List<List<Occurrence>> {
        val ordered = items.sortedBy { it.start }
        val result = mutableListOf<List<Occurrence>>()
        val pending = mutableListOf<Occurrence>()
        val pair = innerWidth >= 230 * scale && rowSpace / limit >= 48 * scale
        fun flush() {
            if (pending.isNotEmpty()) result.add(pending.toList())
            pending.clear()
        }
        for (band in ordered.timeBands()) {
            if (result.size == limit) break
            if (band.first == band.last) {
                pending += ordered[band.first]
                if (pending.size == columns) flush()
            } else {
                flush()
                if (result.size == limit) break
                val entries = ordered.subList(band.first, band.last + 1)
                result += current.visible(entries, if (pair) maxOf(columns, 2) else columns)
            }
        }
        flush()
        return result
    }

    fun week(board: Boolean, layout: BoardLayout = BoardLayout.AUTO): RemoteViews {
        val start = ScheduleEngine.weekStart(today, state.settings.weekStartsSunday)
        val range = "${start.format(shortDate)}–${start.plusDays(6).format(shortDate)}"
        val number = state.semester?.let { ScheduleEngine.weekNumber(it, today, state.settings.weekStartsSunday) }
        val panel = panel(number?.let { strings.getString(R.string.widget_week_number, it) } ?: strings.getString(R.string.platform_week),
            range, true)
        if (!ready) return message(panel, setup())
        val space = rowSpace
        val canFitRows = space >= 7 * (19f * scale + 4f)
        val compactBoard = board && !canFitRows && space >= 99 * scale && innerWidth >= 7 * 38 * scale
        val wide = compactBoard || space >= 144f * scale && when (layout) {
            BoardLayout.AUTO -> width >= 480 * scale
            BoardLayout.COLUMNS -> innerWidth >= 7 * 38 * scale
            BoardLayout.ROWS -> false
        }
        val rows = !wide && canFitRows
        val multiple = board &&
            space / 7 >= 30 * scale + 4 && innerWidth >= 208 * scale
        val items = views(if (rows) R.layout.widget_digest_rows else R.layout.widget_digest_days)
        val days = (0L..6L).associate { i ->
            val date = start.plusDays(i)
            date to schedule.courses(date).filter { it.isActual }
        }
        val tight = innerWidth / 7 < 63 * scale
        val capacity = if (wide) ((space - columnHeader(tight, space)) / ((if (tight) 53 else 61) * scale))
            .toInt().coerceIn(1, if (board) 6 else 2) else 0
        // A narrow weekday column has space for one item per interval. Keep
        // the day's total and link, but never push a concurrent class later.
        val columns = if (!wide) days else days.mapValues { (date, courses) ->
            courses.timeBands().map { band ->
                val overlapping = courses.subList(band.first, band.last + 1)
                if (date == today) current.visible(overlapping, 1).first()
                else overlapping.firstOrNull { it.course.isExam } ?: overlapping.first()
            }
        }
        val sharedStarts = if (wide) {
            columns.values.flatten().map { it.start }.distinct().sorted().takeIf { it.size <= capacity }
        } else null
        val slots = if (board && wide) minOf(capacity,
            (sharedStarts?.size ?: columns.values.maxOf { it.size }).coerceAtLeast(2)) else capacity
        for ((date, courses) in days) {
            val child = if (rows && (!board || innerWidth < 165 * scale)) {
                countRow(date, courses.size)
            } else if (rows && multiple) {
                boardRow(date, courses, space / 7 - 4)
            } else if (rows) {
                val item = if (date == today) current.focus(1).firstOrNull() ?: courses.firstOrNull()
                    else courses.firstOrNull()
                row(date, item, (courses.size - 1).coerceAtLeast(0), weekly = true, details = space / 7 >= 46 * scale)
            } else day(date, columns.getValue(date), courses.size, space, slots, sharedStarts)
            items.addView(R.id.digest_items, child)
        }
        panel.addView(R.id.digest_content, items)
        return panel
    }

    private fun boardRow(date: LocalDate, courses: List<Occurrence>, height: Float): RemoteViews =
        views(R.layout.widget_board_row).apply {
            val active = date == today
            val gutter = 38f * scale
            val across = innerWidth - gutter - 4
            val capacity = ((across + 4) / (78 * scale + 4)).toInt().coerceIn(1, 6)
            val limit = if (courses.size > capacity) ((across - 30 * scale + 4) / (72 * scale + 4))
                .toInt().coerceIn(1, capacity) else capacity
            val visible = current.visible(courses, limit)
            val hidden = courses.size - visible.size
            val span = (across + 4 - if (hidden > 0) 30 * scale else 0f) / visible.size.coerceAtLeast(1) - 4
            setOnClickPendingIntent(R.id.digest_row, link(date))
            setViewLayoutWidth(R.id.digest_weekday, gutter, TypedValue.COMPLEX_UNIT_DIP)
            val stamp = date.format(DateTimeFormatter.ofPattern("EEE", locale)) + "\n" + date.dayOfMonth
            label(R.id.digest_weekday, stamp, if (active) palette.todayText else palette.foreground, 11f)
            fill(R.id.digest_weekday, if (active) palette.todayFill else Color.TRANSPARENT)
            show(R.id.digest_more, hidden > 0)
            if (hidden > 0) {
                fill(R.id.digest_more, palette.tonal)
                label(R.id.digest_more, "+$hidden", palette.onTonal, 11f)
            }
            removeAllViews(R.id.board_cells)
            if (visible.isEmpty()) {
                val empty = views(R.layout.widget_board_cell)
                empty.fill(R.id.digest_slot, palette.dayContainer)
                empty.label(R.id.digest_course, strings.getString(R.string.platform_widget_day_off), palette.secondary, 12f)
                empty.show(R.id.digest_time, false)
                addView(R.id.board_cells, empty)
            }
            visible.forEachIndexed { index, item ->
                val tone = palette.course(item, current.contains(item))
                val cell = views(R.layout.widget_board_cell).apply {
                    if (index > 0) setViewLayoutMargin(R.id.digest_slot, RemoteViews.MARGIN_START, 4f, TypedValue.COMPLEX_UNIT_DIP)
                    fill(R.id.digest_slot, tone.fill)
                    mark(R.id.digest_mark, item, tone.content)
                    val room = item.lesson.location.isNotBlank() && height >= 48 * scale
                    val size = if (span >= 114 * scale && height >= 36 * scale) 14f else 12f
                    label(R.id.digest_course, courseNameSpacing(item.course.name).widgetExcerpt(100), tone.content, size)
                    val resume = current.resumesAt(item)
                    val range = if (resume != null) resume.toString() else if (span >= 78 * scale)
                        "${item.start}–${item.end}" else item.start.toString()
                    label(R.id.digest_time, range, tone.content, if (span >= 85 * scale && height >= 32 * scale) 11f else 10f)
                    show(R.id.digest_room, room)
                    if (room) label(R.id.digest_room, courseLocationSpacing(item.lesson.location).widgetExcerpt(64), tone.content, 11f)
                }
                addView(R.id.board_cells, cell)
            }
            val details = listOf(date.format(dayDate), events(courses.size)) + visible.map(::description)
            setContentDescription(R.id.digest_row, (details + listOfNotNull(if (hidden > 0) more(hidden) else null)).joinToString(", "))
        }

    private fun countRow(date: LocalDate, count: Int): RemoteViews =
        views(R.layout.widget_digest_count).apply {
            val current = date == today
            val ink = if (current) palette.todayText else palette.foreground
            val text = if (innerWidth < 205 * scale) date.format(DateTimeFormatter.ofPattern("EEE d", locale))
                else date.format(dayDate)
            val value = if (innerWidth >= 180 * scale) events(count) else count.toString()
            fill(R.id.digest_row, if (current) palette.todayFill else Color.TRANSPARENT)
            val size = fitSp(13f, minOf((innerWidth - 26) / 6.5f, rowSpace / 10))
            label(R.id.digest_weekday, text, ink, size)
            label(R.id.digest_count, value, if (current) ink else palette.secondary, size)
            setOnClickPendingIntent(R.id.digest_row, link(date))
            setContentDescription(R.id.digest_row, "${date.format(dayDate)}, ${events(count)}")
        }

    private fun row(date: LocalDate, item: Occurrence?, extra: Int, weekly: Boolean, details: Boolean,
                    rowHeight: Float = rowSpace / 7): RemoteViews =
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
            if (weekly) setViewLayoutWidth(R.id.digest_weekday, (if (width < 302 * scale) 42f else 56f) * scale,
                TypedValue.COMPLEX_UNIT_DIP)
            label(R.id.digest_weekday, day, ink, 12f)
            val showTime = !weekly || innerWidth >= 218 * scale
            show(R.id.digest_time_group, showTime)
            val roomy = !weekly && innerWidth >= 210 * scale && rowHeight >= 62f * scale
            val clockWidth = if (weekly) 46f else if (roomy) 64f else 52f
            setViewLayoutWidth(R.id.digest_time_group, clockWidth * scale, TypedValue.COMPLEX_UNIT_DIP)
            if (roomy) {
                setViewLayoutMargin(R.id.digest_time_group, RemoteViews.MARGIN_END, 12f, TypedValue.COMPLEX_UNIT_DIP)
                setViewPadding(R.id.digest_time_group, 0, dp(5), 0, dp(5))
                setInt(R.id.digest_time, "setGravity", android.view.Gravity.CENTER)
                setInt(R.id.digest_end, "setGravity", android.view.Gravity.CENTER)
            }
            val clockInk = if (roomy) requireNotNull(colors).fill else ink
            fill(R.id.digest_time_group, if (roomy) ink else Color.TRANSPARENT)
            label(R.id.digest_time, item?.start?.toString().orEmpty(), clockInk, if (weekly) 12f else 15f)
            show(R.id.digest_end, details && item != null)
            label(R.id.digest_end, item?.end?.toString().orEmpty(), clockInk, 12f)
            val title = item?.let { courseNameSpacing(it.course.name).take(180) } ?: strings.getString(R.string.platform_widget_day_off)
            label(R.id.digest_course, title, ink, if (weekly) 13f else if (roomy) 18f else 15f)
            show(R.id.digest_room, details && !item?.lesson?.location.isNullOrBlank())
            label(R.id.digest_room, item?.let { courseLocationSpacing(it.lesson.location).take(120) }.orEmpty(), ink, 12f)
            mark(R.id.digest_mark, item, ink)
            show(R.id.digest_more, extra > 0)
            fill(R.id.digest_more, android.graphics.Color.argb(36, Color.red(ink), Color.green(ink), Color.blue(ink)))
            label(R.id.digest_more, "+$extra", ink, 11f)
            setContentDescription(R.id.digest_row, listOfNotNull(date.format(dayDate), item?.let(::description) ?: title,
                if (extra > 0) more(extra) else null).joinToString(", "))
        }

    private fun columnHeader(tight: Boolean, space: Float) = when {
        space < 144 * scale -> 44 * scale
        tight -> 60 * scale
        else -> 78 * scale
    }

    private fun day(date: LocalDate, courses: List<Occurrence>, total: Int, space: Float, slots: Int,
                    sharedStarts: List<LocalTime>?): RemoteViews =
        views(R.layout.widget_digest_day).apply {
            val wide = slots > 0
            val activeDate = date == today
            val ink = if (activeDate) palette.todayText else palette.foreground
            val secondary = if (activeDate) ink else palette.secondary
            val span = innerWidth / 7
            val label = date.format(DateTimeFormatter.ofPattern(if (span >= 34f * scale) "EEE" else "EEEEE", locale))
            setOnClickPendingIntent(R.id.digest_day, link(date))
            val tight = wide && span < 63 * scale
            val low = wide && space < 144 * scale
            val showLoad = !wide && space >= 84 * scale && span >= 31
            show(R.id.digest_load, showLoad)
            if (showLoad) {
                setInt(R.id.digest_date_group, "setBackgroundResource", R.drawable.widget_capsule)
                val ids = intArrayOf(R.id.digest_dot1, R.id.digest_dot2, R.id.digest_dot3)
                ids.forEachIndexed { index, id ->
                    val course = courses.getOrNull(index)
                    show(id, course != null)
                    if (course != null) tintIcon(id, if (activeDate) ink else palette.course(course, true).fill)
                }
            }
            fill(R.id.digest_date_group, when {
                activeDate -> palette.todayFill
                showLoad && courses.isNotEmpty() -> palette.dayContainer
                else -> Color.TRANSPARENT
            })
            val pad = when {
                low || tight -> dp(2)
                showLoad -> dp(((space - 68 * scale) / 2).toInt().coerceIn(5, 14))
                space >= 74 * scale -> dp(6)
                else -> 0
            }
            setViewPadding(R.id.digest_date_group, 0, pad, 0, pad)
            val weekdaySize = fitSp(if (span >= 40 * scale) 12f else 11f, minOf(span - 5, space * .36f))
            val dateSize = fitSp(if (span >= 37 * scale) 17f else 14f, (span - 4) / 1.4f)
            centered(R.id.digest_day_label, label, secondary, if (low) 10f else weekdaySize)
            centered(R.id.digest_date, date.dayOfMonth.toString(), ink, if (low) 13f else dateSize, bold = true)
            show(R.id.digest_date, space >= 58f * scale)
            val count = if (total == 0) "—" else if (span >= 34 * scale)
                strings.getString(R.string.widget_short_count, total) else total.toString()
            val countSize = fitSp(11f, minOf(space * .36f, (span - 4) / if (total > 9) 1.45f else 1f))
            centered(R.id.digest_count, count, secondary, if (low) 9f else countSize)
            val visible = if (date != today) courses.take(slots)
                else current.visible(courses, slots)
            setContentDescription(R.id.digest_day,
                (listOf(date.format(dayDate), events(total)) + visible.map(::description)).joinToString(", "))
            show(R.id.digest_column, wide)
            removeAllViews(R.id.digest_column)
            if (wide) {
                val slotHeight = (space - columnHeader(tight, space)) / slots
                for (position in 0 until slots) {
                    val item = if (sharedStarts == null) visible.getOrNull(position)
                        else visible.firstOrNull { it.start == sharedStarts.getOrNull(position) }
                    if (item == null) {
                        addView(R.id.digest_column, views(R.layout.widget_digest_space))
                        continue
                    }
                    addView(R.id.digest_column, columnCell(item, span, slotHeight))
                }
            }
        }

    private fun RemoteViews.centered(view: Int, value: String, color: Int, size: Float, bold: Boolean = false) {
        val gap = if (bold) 2 else 0
        setTextColor(view, color)
        setTextViewTextSize(view, TypedValue.COMPLEX_UNIT_SP, size)
        CourseWidgets.setCenteredDayLabel(this, context, view, value, size, top = gap, bold = bold, bottom = gap)
    }

    // A period has two anchors. The timetable stays aligned when a title
    // wraps, or when the neighboring class has no location.
    private fun columnCell(item: Occurrence, span: Float, cellHeight: Float): RemoteViews =
        views(R.layout.widget_board_period).apply {
            val tight = span < 63 * scale
            val horizontal = if (!tight) 6 else if (span >= 44 * scale) 3 else 2
            val height = (cellHeight - 4) / scale
            val vertical = if (height < 59) 3 else (height * .115f).roundToInt().coerceAtMost(10)
            val inset = dp((vertical * scale).roundToInt())
            setViewPadding(R.id.digest_slot, dp(horizontal), inset, dp(horizontal), inset)
            val tone = palette.course(item, current.contains(item))
            fill(R.id.digest_slot, tone.fill)
            if (!tight) {
                setInt(R.id.digest_course, "setGravity", android.view.Gravity.START)
                setInt(R.id.period_clock, "setGravity", android.view.Gravity.START or android.view.Gravity.CENTER_VERTICAL)
            }

            val room = !tight && height >= 59
            val usable = height - 2 * vertical - if (room) 28 else 14
            val lines = when {
                tight && usable >= 44 -> 3
                usable >= (if (tight) 28 else 33) -> 2
                else -> 1
            }
            val name = courseNameSpacing(item.course.name).widgetExcerpt(96)
            val width = span - 2 - 2 * horizontal
            val titleSize = if (!tight) 13f else fitSp(if (height < 59) 11f else 12f, (width - 1) / 3)
            val title = if (tight && lines >= 2 && width < 4 * titleSize * scale &&
                name.length == 4 && name.all { Character.isIdeographic(it.code) }) {
                name.take(2) + "\n" + name.drop(2)
            } else name
            label(R.id.digest_course, title, tone.content, titleSize)
            setInt(R.id.digest_course, "setMaxLines", lines)

            val start = current.resumesAt(item) ?: item.start
            val marked = item.course.isExam || OccurrenceStatus.MAKEUP in item.statuses
            val timeWidth = width - if (marked) 11 else 0
            val stamp = if (timeWidth >= 60 * scale) "$start–${item.end}" else start.toString()
            val clockSize = fitSp(if (tight) 10f else 11f, (timeWidth - 1) / if (stamp.length > 5) 6.1f else 2.72f)
            val secondary = if (current.contains(item) || palette.highContrast) tone.content
                else androidx.core.graphics.ColorUtils.blendARGB(tone.content, tone.fill, .16f)
            mark(R.id.digest_mark, item, tone.content)
            label(R.id.digest_time, stamp, secondary, clockSize)
            if (room) {
                setViewVisibility(R.id.digest_room, if (item.lesson.location.isBlank()) View.INVISIBLE else View.VISIBLE)
                label(R.id.digest_room, courseLocationSpacing(item.lesson.location).widgetExcerpt(64), secondary, 11f)
            }
        }

    private fun agendaCell(item: Occurrence, room: Boolean, lines: Int, agendaWidth: Float): RemoteViews =
        views(R.layout.widget_digest_slot).apply {
            val colors = palette.course(item, current.contains(item))
            fill(R.id.digest_slot, colors.fill)
            mark(R.id.digest_mark, item, colors.content)
            val range = if (agendaWidth >= 114 * scale) "${item.start}–${item.end}" else item.start.toString()
            label(R.id.digest_time, range, colors.content, 12f)
            val titleSize = if (agendaWidth >= 170 * scale) 17f else 15f
            label(R.id.digest_course, courseNameSpacing(item.course.name).widgetExcerpt(100), colors.content, titleSize)
            setInt(R.id.digest_course, "setMaxLines", lines)
            label(R.id.digest_room, courseLocationSpacing(item.lesson.location).take(64), colors.content, 11f)
            show(R.id.digest_room, room && item.lesson.location.isNotBlank())
            setViewLayoutMargin(R.id.digest_slot, RemoteViews.MARGIN_TOP, 2f, TypedValue.COMPLEX_UNIT_DIP)
            setViewLayoutMargin(R.id.digest_slot, RemoteViews.MARGIN_BOTTOM, 2f, TypedValue.COMPLEX_UNIT_DIP)
            setViewPadding(R.id.digest_slot, dp(10), 0, dp(10), 0)
            setOnClickPendingIntent(R.id.digest_slot, link(item.date))
            setContentDescription(R.id.digest_slot, description(item))
        }
}
