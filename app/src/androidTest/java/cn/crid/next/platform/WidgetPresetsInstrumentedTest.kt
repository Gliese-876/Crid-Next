package cn.crid.next.platform

import android.appwidget.AppWidgetHostView
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProviderInfo
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.Bundle
import android.os.Parcel
import android.util.SizeF
import android.view.View
import android.view.ViewGroup
import android.widget.RemoteViews
import android.widget.FrameLayout
import android.widget.TextView
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import cn.crid.next.MainActivity
import cn.crid.next.R
import cn.crid.next.core.*
import java.io.File
import java.time.LocalDate
import java.time.LocalTime
import org.junit.Assert.*
import org.junit.Test

class WidgetPresetsInstrumentedTest {
    private val instrumentation get() = InstrumentationRegistry.getInstrumentation()
    private val context get() = instrumentation.targetContext
    private val today = LocalDate.of(2026, 12, 16)
    private val next = today.plusDays(1)
    private val morning = LocalTime.of(7, 45)
    private val holidays = HolidayCalendar()

    private fun fixture(sunday: Boolean = false): AppState {
        val semester = Semester("term", "Autumn", "2026-11-09", "2027-03-14", 18, emptyList())
        val names = listOf("微积分", "大学英语", "交互设计", "数据结构", "中国古代文学", "体育")
        val rooms = listOf("理科楼 A204", "外语楼 210", "主楼 216", "机房 201", "文学院 302", "西操场")
        val times = listOf("08:00" to "09:40", "10:00" to "11:40", "13:30" to "15:10", "18:00" to "20:35")
        val courses = listOf(listOf(0,4),listOf(1,3,2),listOf(0,2,5),listOf(3,1),
            listOf(4,2,0),listOf(5),emptyList()).flatMapIndexed { i, sequence ->
            sequence.mapIndexed { k, subject ->
                val date = today.plusDays(i - 2L)
                val (start, end) = times[k]
                Course("${i}_$k", names[subject], lessons = listOf(Lesson(date = date.toString(),
                    startTime = start, endTime = end, location = rooms[subject])), isExam = i == 4 && k == 0)
            }
        }
        val plan = Plan("plan", semester.id, "Fall schedule", CourseColors.assign(courses))
        return AppState(listOf(semester), listOf(plan), semester.id, plan.id,
            Settings(language = Language.ZH_CN, holidaysEnabled = false, weekStartsSunday = sunday))
    }

    private fun draw(
        preset: WidgetPreset, size: SizeF, state: AppState = fixture(), time: LocalTime = morning,
        dark: Boolean = false, host: Context = context, layout: BoardLayout = BoardLayout.AUTO,
    ): RemoteViews = preset.render(host, PlatformText.context(host, state.settings.language),
        99821 + preset.ordinal, size, state, holidays, today.atTime(time),
        WidgetSchedule(state, holidays), CourseWidgets.Palette(host, dark), layout)

    private fun capture(root: View, name: String) {
        val folder = File(context.getExternalFilesDir(null), "widget-presets").apply { mkdirs() }
        val bitmap = Bitmap.createBitmap(root.width, root.height, Bitmap.Config.ARGB_8888)
        try {
            root.draw(Canvas(bitmap))
            File(folder, "$name.png").outputStream().use { assertTrue(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)) }
        } finally { bitmap.recycle() }
    }

    @Test fun commonHomeScreenShapesKeepACompleteTimeWhenStretched() = instrumentation.runOnMainSync {
        val sizes = listOf(144 to 58, 168 to 74, 156 to 156, 180 to 180,
            280 to 132, 320 to 160, 360 to 180, 412 to 190, 320 to 320, 388 to 385)
        val issues = mutableListOf<String>()
        for ((w, h) in sizes) for (dark in listOf(false, true)) {
            val presets = when {
                h < 100 -> listOf(WidgetPreset.STRIP)
                w < 220 -> listOf(WidgetPreset.NEXT, WidgetPreset.TODAY)
                h < 210 -> WidgetPreset.entries
                else -> listOf(WidgetPreset.AGENDA, WidgetPreset.BOARD, WidgetPreset.WEEK, WidgetPreset.TODAY)
            }
            for (preset in presets) {
                val size = SizeF(w.toFloat(), h.toFloat())
                val key = "home-${preset.name}-${w}x${h}-${if (dark) "dark" else "light"}"
                val root = inflateWidget(draw(preset, size, dark = dark), size)
                capture(root, key)
                if (preset == WidgetPreset.STRIP || preset == WidgetPreset.NEXT) {
                    assertTrue(key, root.findViewById<TextView>(R.id.next_time).text.contains("08:00"))
                    if (w >= 280) {
                        val clock = root.findViewById<View>(R.id.next_when)
                        val details = root.findViewById<View>(R.id.next_details)
                        assertTrue(key, clock.right <= details.left && details.width > clock.width)
                        assertTrue(key, root.findViewById<TextView>(R.id.next_end).text.contains("09:40"))
                    }
                    inspectLines(root, key, issues)
                }
            }
        }
        assertTrue(issues.joinToString("\n"), issues.isEmpty())
    }

    @Test fun preferredShapesRenderTogetherAndKeepTheirContentsAfterResize() = instrumentation.runOnMainSync {
        val sizes = arrayListOf(SizeF(166f, 77f), SizeF(166f, 166f), SizeF(344f, 166f), SizeF(344f, 344f))
        val state = fixture()
        for (dark in listOf(false, true)) {
            val frame = FrameLayout(context)
            frame.setBackgroundColor(if (dark) 0xff22232b.toInt() else 0xffdfe1ec.toInt())
            fun mount(preset: WidgetPreset, size: SizeF, x: Int, y: Int, time: LocalTime) {
                val host = AppWidgetHostView(context)
                frame.addView(host, host.widgetLayoutParams(size).apply {
                    leftMargin = host.widgetPixels(x.toFloat())
                    topMargin = host.widgetPixels(y.toFloat())
                })
                host.measureWidgetHost(size)
                host.updateAppWidget(draw(preset, size, state, time, dark))
            }
            mount(WidgetPreset.NEXT, sizes[1], 16, 16, morning)
            mount(WidgetPreset.STRIP, sizes[0], 194, 16, LocalTime.of(9, 55))
            mount(WidgetPreset.STRIP, sizes[0], 194, 105, LocalTime.of(13, 25))
            mount(WidgetPreset.STRIP, sizes[2], 16, 194, LocalTime.of(9, 45))
            mount(WidgetPreset.BOARD, sizes[3], 372, 16, morning)
            frame.measureWidgetHost(SizeF(732f, 376f))
            assertEquals(5, frame.childCount)
            capture(frame, if (dark) "sizes-dark" else "sizes-light")
        }
        val host = AppWidgetHostView(context)
        host.measureWidgetHost(sizes[0])
        host.updateAppWidget(RemoteViews(sizes.associateWith { draw(WidgetPreset.STRIP, it) }))
        for (size in sizes + sizes.reversed()) {
            host.measureWidgetHost(size)
            host.requestLayout()
            host.measureWidgetHost(size)
            val fields = widgetTexts(host)
            assertTrue("$size $fields", fields.any { "08:00" in it } && "微积分" in fields)
            val panel = host.findViewById<View>(R.id.next_details)
            assertEquals("Use the two panels only in landscape at $size", size == sizes[2], panel != null)
        }
    }

    @Test fun themesAndResponsiveSizesRenderAtHomeScreenScale() = instrumentation.runOnMainSync {
        val sizes = listOf(
            WidgetPreset.STRIP to SizeF(320f, 64f), WidgetPreset.NEXT to SizeF(168f, 168f),
            WidgetPreset.TODAY to SizeF(170f, 170f), WidgetPreset.AGENDA to SizeF(320f, 228f),
            WidgetPreset.GLANCE to SizeF(320f, 135f), WidgetPreset.BOARD to SizeF(320f, 308f),
            WidgetPreset.WEEK to SizeF(325f, 390f), WidgetPreset.BOARD to SizeF(690f, 354f),
            WidgetPreset.STRIP to SizeF(310f, 137f), WidgetPreset.STRIP to SizeF(225f, 55f), WidgetPreset.AGENDA to SizeF(235f, 150f),
            WidgetPreset.BOARD to SizeF(245f, 242f), WidgetPreset.GLANCE to SizeF(222f, 96f)
        )
        for (dark in listOf(false, true)) for ((preset, size) in sizes) {
            val root = inflateWidget(draw(preset, size, dark = dark), size)
            val key = "${preset.name}-${size.width.toInt()}-${if(dark) "dark" else "light"}"
            capture(root, key)
            if (preset == WidgetPreset.BOARD || preset == WidgetPreset.GLANCE) {
                val days = root.findViewById<ViewGroup>(R.id.digest_items)
                assertEquals(key, 7, days.childCount)
                repeat(7) { index ->
                    val day = days.getChildAt(index)
                    assertTrue(key, day.width > 0 && day.height > 0 && day.hasOnClickListeners())
                    assertTrue(key, day.right <= days.width && day.bottom <= days.height)
                }
            }
            if (preset == WidgetPreset.AGENDA) {
                assertTrue(key, widgetTexts(root).contains("微积分"))
                assertTrue(key, widgetDescendants(root).any { it.id == R.id.digest_row && it.height > 0 })
            }
        }
    }

    @Test fun providerMetadataAndPreviewsExposeDistinctPlacements() = instrumentation.runOnMainSync {
        val registered = AppWidgetManager.getInstance(context).installedProviders
            .filter { it.provider.packageName == context.packageName }
        val expected = mapOf(WidgetPreset.STRIP to (2 to 1), WidgetPreset.NEXT to (2 to 2),
            WidgetPreset.TODAY to (2 to 2), WidgetPreset.AGENDA to (4 to 3), WidgetPreset.GLANCE to (4 to 2),
            WidgetPreset.BOARD to ((if (context.resources.configuration.smallestScreenWidthDp >= 600) 6 else 4) to 4),
            WidgetPreset.WEEK to (4 to 5))
        assertEquals(expected.keys, registered.mapNotNull { WidgetPreset.forComponent(it.provider) }.toSet())
        for (info in registered) {
            val preset = requireNotNull(WidgetPreset.forComponent(info.provider))
            assertEquals(expected.getValue(preset), info.targetCellWidth to info.targetCellHeight)
            assertEquals(AppWidgetProviderInfo.RESIZE_BOTH, info.resizeMode)
            assertTrue("Allow narrowing ${preset.name}", info.minResizeWidth in 1 until info.minWidth)
            assertTrue("Allow shortening ${preset.name}", info.minResizeHeight in 1 until info.minHeight)
            assertTrue("Allow widening ${preset.name}", info.maxResizeWidth > info.minWidth)
            assertTrue("Allow height growth for ${preset.name}", info.maxResizeHeight > info.minHeight)
            assertEquals(preset.preview, info.previewLayout)
            val preview = inflateWidget(RemoteViews(context.packageName, preset.preview), preset.previewSize)
            assertTrue(widgetTexts(preview).any(String::isNotBlank))
            assertFalse(widgetTexts(preview).contains("Fall schedule"))
            capture(preview, "picker-${preset.name}")
        }
    }

    @Test fun onlyNextCanCrossMidnightAndOldViewsDoNotLeak() = instrumentation.runOnMainSync {
        val state = fixture()
        val lastEnd = LocalTime.of(15, 10)
        for (preset in listOf(WidgetPreset.STRIP, WidgetPreset.NEXT, WidgetPreset.AGENDA)) {
            val size = preset.previewSize
            val root = inflateWidget(draw(preset, size, state, LocalTime.of(9, 10)), size)
            assertTrue(widgetTexts(root).contains("微积分"))
            draw(preset, size, state, lastEnd).reapply(context, root)
            root.measureWidgetHost(size)
            val words = widgetTexts(root)
            if (preset == WidgetPreset.AGENDA) {
                assertTrue(words.contains("今日课程已结束"))
                assertFalse(words.contains("数据结构"))
            } else {
                assertTrue(words.contains("明天"))
                assertTrue(words.contains("数据结构"))
            }
            assertFalse(words.contains("微积分"))
            draw(preset, size, AppState(settings = state.settings)).reapply(context, root)
            root.measureWidgetHost(size)
            assertFalse(widgetTexts(root).contains("数据结构"))
            assertTrue(widgetTexts(root).contains("创建学期，安排课程"))
            draw(preset, size, state, morning).reapply(context, root)
            root.measureWidgetHost(size)
            assertTrue(widgetTexts(root).contains("微积分"))
        }
    }

    @Test fun largerTextKeepsCompleteLinesInSmallHostsAndWideBoards() = instrumentation.runOnMainSync {
        val sizes = listOf(
            WidgetPreset.STRIP to SizeF(104f, 48f),
            WidgetPreset.STRIP to SizeF(152f, 48f),
            WidgetPreset.STRIP to SizeF(300f, 64f),
            WidgetPreset.NEXT to SizeF(104f, 48f),
            WidgetPreset.NEXT to SizeF(104f, 100f),
            WidgetPreset.TODAY to SizeF(104f, 48f),
            WidgetPreset.TODAY to SizeF(130f, 240f),
            WidgetPreset.AGENDA to SizeF(120f, 72f),
            WidgetPreset.AGENDA to SizeF(400f, 174f),
            WidgetPreset.AGENDA to SizeF(640f, 260f),
            WidgetPreset.GLANCE to SizeF(144f, 64f),
            WidgetPreset.GLANCE to SizeF(160f, 460f),
            WidgetPreset.WEEK to SizeF(144f, 80f),
            WidgetPreset.BOARD to SizeF(144f, 80f),
            WidgetPreset.BOARD to SizeF(182f, 430f),
            WidgetPreset.BOARD to SizeF(480f, 320f),
            WidgetPreset.NEXT to SizeF(168f, 168f),
            WidgetPreset.AGENDA to SizeF(184f, 120f),
            WidgetPreset.AGENDA to SizeF(320f, 230f),
            WidgetPreset.GLANCE to SizeF(200f, 88f),
            WidgetPreset.GLANCE to SizeF(320f, 128f),
            WidgetPreset.BOARD to SizeF(224f, 216f),
            WidgetPreset.BOARD to SizeF(300f, 280f),
            WidgetPreset.BOARD to SizeF(690f, 360f)
        )
        val issues = mutableListOf<String>()
        for (font in listOf(1f, 1.35f, 2f)) {
            val host = context.createConfigurationContext(Configuration(context.resources.configuration).apply { fontScale = font })
            for (language in listOf(Language.EN, Language.ZH_CN, Language.ZH_TW)) {
                val state = fixture().let { it.copy(settings = it.settings.copy(language = language)) }
                val plan = requireNotNull(state.plan)
                val examState = state.copy(plans = listOf(plan.copy(courses = plan.courses.map {
                    if (it.id != "2_0") it else it.copy(isExam = true, name = "Python 程序设计与数据分析")
                })))
                for ((preset, size) in sizes) {
                    for (hour in listOf(7, 9, 21)) {
                        val source = if (hour == 9) examState else state
                        val label = "${preset.name}-${size.width.toInt()}-${language.name}-$font-$hour"
                        val root = inflateWidget(draw(preset, size, source, time = LocalTime.of(hour, 0), host = host), size, host)
                        if (font == 2f && language == Language.EN) capture(root, "stress-$label")
                        inspectLines(root, label, issues)
                    }
                }
            }
        }
        assertTrue(issues.take(18).joinToString("\n"), issues.isEmpty())
    }

    private fun inspectLines(root: View, label: String, issues: MutableList<String>) {
        for (field in widgetDescendants(root).filterIsInstance<TextView>()) {
            if (field.text.isEmpty()) continue
            val line = field.layout
            val parent = field.parent as View
            val bottom = if (line != null && line.lineCount != 0)
                field.baseline - line.getLineBaseline(0) + line.getLineBottom(line.lineCount - 1) else 0
            val ellipsis = line != null && line.lineCount > 0 && line.getEllipsisCount(0) > 0
            val clock = field.id == R.id.next_time || field.id == R.id.digest_time || field.id == R.id.digest_end
            if (field.height == 0 || field.width == 0 || field.bottom > parent.height + 1 ||
                field.right > parent.width + 1 || bottom > field.height + 2 ||
                ellipsis && (clock || line.getEllipsisStart(0) == 0)) {
                issues += "$label ${field.text} ${field.width}x${field.height} line $bottom ellipsis=$ellipsis"
            }
        }
    }

    @Test fun aBreakBetweenConsecutivePeriodsNeverCountsAsInClass() = instrumentation.runOnMainSync {
        val base = fixture()
        val semester = requireNotNull(base.semester).copy(periods = listOf(
            Period(1, "08:00", "08:45"), Period(2, "09:00", "09:45")))
        val course = Course(name = "Algebra", lessons = (1..2).map { n ->
            Lesson(date = today.toString(), weekday = 3, startPeriod = n, endPeriod = n, location = "A101")
        })
        val state = base.copy(semesters = listOf(semester), plans = listOf(requireNotNull(base.plan).copy(courses = listOf(course))))
        val time = LocalTime.of(8, 45)
        for (preset in listOf(WidgetPreset.NEXT, WidgetPreset.STRIP, WidgetPreset.AGENDA, WidgetPreset.BOARD)) {
            val size = preset.previewSize
            val root = inflateWidget(draw(preset, size, state, time), size)
            val words = widgetTexts(root)
            assertFalse(preset.name, "正在上课" in words)
            assertTrue("${preset.name} $words", "09:00" in words)
        }
    }

    @Test fun simultaneousEventsStayInOneBandAndDoNotDisplaceLaterEvents() = instrumentation.runOnMainSync {
        val state = fixture()
        val plan = requireNotNull(state.plan)
        val exam = Course(name = "随堂考试", isExam = true, lessons = listOf(Lesson(
            date = today.toString(), startTime = "08:20", endTime = "09:10", location = "A210")))
        val collision = state.copy(plans = listOf(plan.copy(courses = plan.courses + exam)))
        val time = LocalTime.of(8, 40)
        val size = SizeF(344f, 166f)
        val agenda = inflateWidget(draw(WidgetPreset.AGENDA, size, collision, time), size)
        val pair = agenda.findViewById<ViewGroup>(R.id.digest_group)
        assertEquals(2, pair.childCount)
        assertTrue(pair.getChildAt(0).right <= pair.getChildAt(1).left)
        assertTrue(widgetTexts(pair).containsAll(listOf("微积分", "随堂考试")))
        val boardSize = SizeF(690f, 354f)
        val board = inflateWidget(draw(WidgetPreset.BOARD, boardSize, collision, time), boardSize)
        val day = board.findViewById<ViewGroup>(R.id.digest_items).getChildAt(2)
        val names = widgetDescendants(day).filterIsInstance<TextView>().filter { it.id == R.id.digest_course }
        assertEquals(listOf("随堂考试", "交互设计", "体育"), names.map { it.text.toString() })
    }

    @Test fun tabletColumnsReserveTheSameSlotForTheSameTimeEvenOnQuietDays() = instrumentation.runOnMainSync {
        val size = SizeF(690f, 354f)
        val root = inflateWidget(draw(WidgetPreset.BOARD, size), size)
        val days = root.findViewById<ViewGroup>(R.id.digest_items)
        val mornings = List(6) { index ->
            val column = days.getChildAt(index).findViewById<ViewGroup>(R.id.digest_column)
            assertEquals(3, column.childCount)
            val first = column.getChildAt(0)
            assertTrue(first.findViewById<TextView>(R.id.digest_time).text.startsWith("08:00"))
            first.height
        }
        assertTrue(mornings.min() > 0 && mornings.max() - mornings.min() <= 1)
        assertEquals(1, widgetDescendants(days).count { it.id == R.id.digest_mark })
    }

    @Test fun periodTitlesAndTimesKeepTheirEdgesWhenNamesWrap() = instrumentation.runOnMainSync {
        val size = SizeF(344f, 344f)
        val root = inflateWidget(draw(WidgetPreset.BOARD, size, layout = BoardLayout.COLUMNS), size)
        val days = root.findViewById<ViewGroup>(R.id.digest_items)
        val firstPeriod = List(6) {
            days.getChildAt(it).findViewById<ViewGroup>(R.id.digest_column).getChildAt(0)
        }
        val titles = firstPeriod.map { it.findViewById<TextView>(R.id.digest_course) }
        val clocks = firstPeriod.map { it.findViewById<View>(R.id.period_clock) }
        assertEquals(1, titles[0].lineCount)
        assertEquals(2, titles[1].lineCount)
        assertEquals("中国古代文学", titles[4].text.toString())
        assertEquals(2, titles[4].lineCount)
        assertTrue(titles[4].layout.getEllipsisCount(1) == 0)
        assertTrue(clocks[4].findViewById<View>(R.id.digest_mark).visibility == View.VISIBLE)
        assertEquals(1, titles.map { it.top }.distinct().size)
        assertTrue(clocks.maxOf { it.bottom } - clocks.minOf { it.bottom } <= 1)
        firstPeriod.indices.forEach { index ->
            val cell = firstPeriod[index]
            assertTrue(titles[index].top < cell.height / 5)
            assertTrue(clocks[index].bottom > cell.height * 4 / 5)
            val title = titles[index]
            assertTrue(title.top + title.layout.height < clocks[index].top)
        }
    }

    @Test fun boardChoicesShowSeveralCoursesPerDayAndAdaptToFontSize() = instrumentation.runOnMainSync {
        val issues = mutableListOf<String>()
        for (size in listOf(SizeF(344f, 344f), SizeF(304f, 300f), SizeF(704f, 344f), SizeF(344f, 166f))) {
            for (layout in BoardLayout.entries) for (font in listOf(1f, 1.5f, 2f)) {
                val host = context.createConfigurationContext(Configuration(context.resources.configuration).apply { fontScale = font })
                for (dark in listOf(true, false)) {
                    val remote = draw(WidgetPreset.BOARD, size, time = LocalTime.of(10, 45), dark = dark, host = host, layout = layout)
                    val root = inflateWidget(remote, size, host)
                    inspectLines(root, "$size $font $layout", issues)
                    if (font != 1f) continue
                    val days = root.findViewById<ViewGroup>(R.id.digest_items)
                    assertEquals(7, days.childCount)
                    if (size.height == 166f) {
                        for (i in 0 until 6) {
                            val slot = days.getChildAt(i).findViewById<ViewGroup>(R.id.digest_column).getChildAt(0)
                            val stamp = slot.findViewById<View>(R.id.period_clock)
                            assertTrue("Time hidden in $layout day $i", stamp.bottom <= slot.height - slot.paddingBottom)
                        }
                        val today = widgetTexts(days.getChildAt(2)).map { it.replace("\n", "") }
                        assertTrue("$layout $today", "交互设计" in today && "10:00" in today)
                    }
                    if (size.height >= 300 && size.width >= 344) {
                        val wed = days.getChildAt(2)
                        val titles = widgetTexts(wed).map { it.replace("\n", "") }
                        assertTrue("$size $layout $titles", titles.containsAll(listOf("微积分", "交互设计", "体育")))
                        val columns = layout == BoardLayout.COLUMNS || layout == BoardLayout.AUTO && size.width >= 480
                        assertNotNull(wed.findViewById<View>(if (columns) R.id.digest_column else R.id.board_cells))
                        assertTrue(wed.hasOnClickListeners())
                    }
                    capture(root, "board-$layout-${size.width.toInt()}-${size.height.toInt()}-$dark")
                }
            }
        }
        assertTrue(issues.take(10).joinToString("\n"), issues.isEmpty())
    }

    @Test fun resizingUsesHostOrientationAndStaysUnderTheTransportBudget() = instrumentation.runOnMainSync {
        val options = Bundle().apply { putParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES,
            ArrayList(List(40) { i -> SizeF(232f + i * 24f, 240f + i * 16f) } + SizeF(660f, 280f))) }
        val state = fixture()
        for (preset in WidgetPreset.entries.filter { it !in listOf(WidgetPreset.TODAY, WidgetPreset.WEEK) }) {
            val unmeasured = Bundle().apply {
                putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 0)
                putInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 0)
            }
            assertEquals(listOf(preset.previewSize), preset.sizes(unmeasured, 1f))
            val sizes = preset.sizes(options, 1f)
            assertTrue(sizes.size in 1..6)
            assertTrue(sizes.any { it.width >= 560f } && sizes.any { it.width < 250f })
            val remote = RemoteViews(sizes.associateWith { draw(preset, it, state) })
            val parcel = Parcel.obtain()
            try {
                remote.writeToParcel(parcel, 0)
                assertTrue("${preset.name} exceeds the widget budget: ${parcel.dataSize()}", parcel.dataSize() < 900 * 1024)
                parcel.setDataPosition(0)
                val copy = RemoteViews.CREATOR.createFromParcel(parcel)
                assertNotNull(inflateWidget(copy, sizes.first()))
            } finally { parcel.recycle() }
        }
    }

    /** Resizing a single placement must reflow, including the frame already
     * on screen. Switch back at the end to catch stale text and touch regions. */
    @Test fun oneHostResizesAlongBothAxesAndBackForEachPreset() = instrumentation.runOnMainSync {
        for (preset in WidgetPreset.entries) {
            val path = when (preset) {
                WidgetPreset.NEXT, WidgetPreset.STRIP -> listOf(SizeF(112f, 52f), SizeF(292f, 52f),
                    SizeF(292f, 196f), SizeF(420f, 196f), SizeF(172f, 196f))
                WidgetPreset.TODAY -> listOf(SizeF(112f, 52f), SizeF(340f, 52f), SizeF(340f, 164f),
                    SizeF(340f, 380f), SizeF(170f, 380f))
                WidgetPreset.AGENDA -> listOf(SizeF(120f, 80f), SizeF(304f, 80f), SizeF(304f, 238f),
                    SizeF(412f, 238f), SizeF(620f, 238f))
                WidgetPreset.BOARD, WidgetPreset.GLANCE, WidgetPreset.WEEK -> listOf(SizeF(144f, 80f),
                    SizeF(320f, 80f), SizeF(320f, 145f), SizeF(320f, 320f), SizeF(690f, 320f))
            }
            val options = Bundle().apply {
                putParcelableArrayList(AppWidgetManager.OPTION_APPWIDGET_SIZES, ArrayList(path))
            }
            val sizes = preset.sizes(options, 1f)
            val frame = AppWidgetHostView(context)
            frame.measureWidgetHost(path.first())
            val views = RemoteViews(sizes.associateWith { draw(preset, it) })
            frame.updateAppWidget(views)
            var first: List<String>? = null
            for (size in path + path.reversed()) {
                val key = "resize-${preset.name}-${size.width.toInt()}x${size.height.toInt()}"
                frame.measureWidgetHost(size)
                frame.requestLayout()
                frame.measureWidgetHost(size)
                val root = requireNotNull(frame.getChildAt(0))
                assertEquals(key, frame.width, root.width)
                assertEquals(key, frame.height, root.height)
                val texts = widgetTexts(root)
                if (size == path.first()) {
                    first?.let { assertEquals(key, it, texts) }
                    first = texts
                }
                capture(root, key)
                val visible = widgetDescendants(root)
                fun count(id: Int) = visible.count { it.id == id }
                when (preset) {
                    WidgetPreset.STRIP, WidgetPreset.NEXT -> {
                        assertTrue(key, "微积分" in texts && texts.any { it.contains("08:00") })
                        assertEquals(key, size.width >= 152, count(R.id.next_room) > 0)
                        assertTrue(key, root.hasOnClickListeners())
                    }
                    WidgetPreset.TODAY -> {
                        assertTrue(key, texts.any { it.contains("微积分") })
                        if (size.height < 140) assertEquals(key, 1, count(R.id.next_name))
                        else assertEquals(key, size.width >= 300, count(R.id.widget_columns) > 0)
                    }
                    WidgetPreset.AGENDA -> {
                        assertEquals(key, if (size.height < 120) 1 else 3, count(R.id.digest_course))
                        val columns = visible.filter { it.id == R.id.digest_course }.map { text ->
                            val rect = android.graphics.Rect(0, 0, text.width, text.height)
                            frame.offsetDescendantRectToMyCoords(text, rect)
                            assertTrue(key, rect.width() > 0 && rect.right <= frame.width && rect.bottom <= frame.height)
                            rect.left
                        }.distinct().size
                        assertEquals(key, if (size.width > 600) 3 else if (size.width > 400) 2 else 1, columns)
                    }
                    else -> {
                        if (preset == WidgetPreset.WEEK && size.height >= 280) {
                            assertEquals(key, 1, count(R.id.widget_list))
                            assertEquals(key, size.width > 440, count(R.id.widget_columns) > 0)
                        } else {
                            val days = root.findViewById<ViewGroup>(R.id.digest_items)
                            assertEquals(key, 7, days.childCount)
                            repeat(7) { assertTrue(key, days.getChildAt(it).hasOnClickListeners()) }
                            assertEquals(key, size.width >= 480, count(R.id.digest_column) == 7)
                            assertEquals(key, size.height >= 280 && size.width < 480, count(R.id.digest_row) == 7)
                        }
                    }
                }
            }
        }
    }

    @Test fun sizeThresholdsKeepTimesVisibleAndEmptyStatesReadable() = instrumentation.runOnMainSync {
        val base = fixture()
        val noTimetable = AppState(settings = base.settings.copy(language = Language.EN))
        val finished = LocalTime.of(21, 0)
        val targets = listOf(
            WidgetPreset.STRIP to listOf(104 to 48, 151 to 99, 152 to 59, 152 to 99, 188 to 100, 350 to 93, 840 to 340),
            WidgetPreset.NEXT to listOf(104 to 48, 104 to 100, 108 to 125, 188 to 141, 220 to 180, 840 to 420),
            WidgetPreset.TODAY to listOf(104 to 48, 139 to 200, 250 to 139, 488 to 104, 546 to 140, 1040 to 104),
            WidgetPreset.AGENDA to listOf(120 to 72, 145 to 106, 220 to 108, 372 to 150, 546 to 114, 570 to 228, 1200 to 960),
            WidgetPreset.BOARD to listOf(144 to 80, 200 to 108, 205 to 214, 280 to 228, 480 to 224, 1440 to 1100),
            WidgetPreset.GLANCE to listOf(144 to 64, 180 to 85, 260 to 108, 306 to 140, 500 to 210, 1320 to 680),
            WidgetPreset.WEEK to listOf(144 to 80, 176 to 386, 210 to 125, 242 to 270, 500 to 279)
        )
        val issues = mutableListOf<String>()
        for (font in listOf(1f, 1.5f, 2f)) {
            val host = context.createConfigurationContext(Configuration(context.resources.configuration).apply { fontScale = font })
            for ((preset, dimensions) in targets) for ((w, h) in dimensions) {
                val size = SizeF(w.toFloat(), h.toFloat())
                val key = "${preset.name} ${w}x$h $font"
                val empty = inflateWidget(draw(preset, size, noTimetable, host = host), size, host)
                val fields = widgetDescendants(empty).filterIsInstance<TextView>()
                val message = fields.firstOrNull { it.id == R.id.digest_message || it.id == R.id.next_name || it.id == R.id.widget_empty }
                if (message == null || message.text.isEmpty() || message.layout == null ||
                    (0 until message.layout.lineCount).any { message.layout.getEllipsisCount(it) != 0 }) {
                    capture(empty, "setup-${preset.name}-$w-$h-$font")
                    issues += "$key truncated setup"
                }
                inspectLines(empty, "$key setup", issues)
                for (time in listOf(morning, finished)) {
                    val view = inflateWidget(draw(preset, size, base, time, host = host), size, host)
                    inspectLines(view, "$key $time", issues)
                    if (font == 1f && time == morning && w >= 480) capture(view, "edge-${preset.name}-$w-$h")
                }
            }
        }
        assertTrue(issues.take(20).joinToString("\n"), issues.isEmpty())
    }

    @Test fun compressedDayMakesUseOfExtraColumnsAndKeepsTheLastRowWhole() = instrumentation.runOnMainSync {
        val state = fixture()
        val compact = SizeF(304f, 104f)
        val host = inflateWidget(draw(WidgetPreset.TODAY, compact, state), compact)
        for ((size, expected) in listOf(compact to 1, SizeF(488f, 104f) to 2, SizeF(1040f, 104f) to 3,
            SizeF(672f, 224f) to 3, compact to 1)) {
            draw(WidgetPreset.TODAY, size, state).reapply(context, host)
            (host.parent as View).measureWidgetHost(size)
            val titles = widgetDescendants(host).filter { it.id == R.id.digest_course || it.id == R.id.next_name }
            assertEquals("Visible classes at $size", expected, titles.size)
            assertTrue(titles.all { it.width > 0 && it.height > 0 })
            capture(host, "strip-${size.width.toInt()}-${size.height.toInt()}")
        }
        val agenda = SizeF(412f, 238f)
        val rows = inflateWidget(draw(WidgetPreset.AGENDA, agenda, state), agenda).findViewById<ViewGroup>(R.id.digest_items)
        assertEquals(2, rows.childCount)
        val first = rows.getChildAt(0) as ViewGroup
        assertEquals(2, first.childCount)
        assertEquals(first.width, rows.getChildAt(1).width)
        assertTrue(rows.getChildAt(1).hasOnClickListeners())
    }

    @Test fun dayOnlyAndCrossDayRulesSurviveEveryShape() = instrumentation.runOnMainSync {
        val host = AppWidgetHostView(context)
        val state = fixture()
        for (preset in listOf(WidgetPreset.STRIP, WidgetPreset.NEXT, WidgetPreset.TODAY, WidgetPreset.AGENDA)) {
            for (size in listOf(SizeF(120f, 72f), SizeF(290f, 72f), SizeF(162f, 164f), SizeF(412f, 312f))) {
                host.measureWidgetHost(size)
                host.updateAppWidget(draw(preset, size, state, LocalTime.of(15, 10)))
                host.measureWidgetHost(size)
                val words = widgetTexts(host)
                val label = "$preset $size $words"
                val future = preset == WidgetPreset.NEXT || preset == WidgetPreset.STRIP
                assertEquals(label, future, "数据结构" in words)
                assertEquals(label, !future, "今日课程已结束" in words)
                if (future) assertTrue(label, words.any { it.contains("12/17") || it.contains("明天") })
                assertFalse(label, "体育" in words)
            }
        }
    }

    @Test fun nextMeetingAndDayCellsOpenTheirDisplayedDate() {
        val start = Intent(context, MainActivity::class.java).setAction(Intent.ACTION_MAIN).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        ActivityScenario.launch<MainActivity>(start).use { scenario ->
            try {
                scenario.onActivity { activity ->
                    val size = WidgetPreset.NEXT.previewSize
                    val root = inflateWidget(draw(WidgetPreset.NEXT, size, time = LocalTime.of(19,0)), size, activity)
                    val host = root.parent as View
                    activity.addContentView(host, host.widgetLayoutParams(size))
                    host.measureWidgetHost(size)
                    assertTrue(root.performClick())
                }
                awaitWidgetIntent(scenario, "today", next)
                for ((preset, sunday) in listOf(WidgetPreset.GLANCE to true, WidgetPreset.BOARD to false)) {
                    val size = preset.previewSize
                    scenario.onActivity { activity ->
                        val widget = inflateWidget(draw(preset, size, fixture(sunday)), size, activity)
                        val host = widget.parent as View
                        activity.addContentView(host, host.widgetLayoutParams(size))
                        host.measureWidgetHost(size)
                        assertTrue(widget.findViewById<ViewGroup>(R.id.digest_items).getChildAt(6).performClick())
                    }
                    awaitWidgetIntent(scenario, "today", ScheduleEngine.weekStart(today, sunday).plusDays(6))
                }
            } finally { scenario.onActivity { it.intent = start } }
        }
    }
}
