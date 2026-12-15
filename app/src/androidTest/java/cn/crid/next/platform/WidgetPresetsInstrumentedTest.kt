package cn.crid.next.platform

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
        dark: Boolean = false, host: Context = context,
    ): RemoteViews = preset.render(host, PlatformText.context(host, state.settings.language),
        99821 + preset.ordinal, size, state, holidays, today.atTime(time),
        WidgetSchedule(state, holidays), CourseWidgets.Palette(host, dark))

    private fun capture(root: View, name: String) {
        val folder = File(context.getExternalFilesDir(null), "widget-presets").apply { mkdirs() }
        val bitmap = Bitmap.createBitmap(root.width, root.height, Bitmap.Config.ARGB_8888)
        try {
            root.draw(Canvas(bitmap))
            File(folder, "$name.png").outputStream().use { assertTrue(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)) }
        } finally { bitmap.recycle() }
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
        val expected = mapOf(WidgetPreset.STRIP to (4 to 1), WidgetPreset.NEXT to (2 to 2),
            WidgetPreset.TODAY to (2 to 2), WidgetPreset.AGENDA to (4 to 3), WidgetPreset.GLANCE to (4 to 2),
            WidgetPreset.BOARD to ((if (context.resources.configuration.smallestScreenWidthDp >= 600) 6 else 4) to 4),
            WidgetPreset.WEEK to (4 to 5))
        assertEquals(expected.keys, registered.mapNotNull { WidgetPreset.forComponent(it.provider) }.toSet())
        for (info in registered) {
            val preset = requireNotNull(WidgetPreset.forComponent(info.provider))
            assertEquals(expected.getValue(preset), info.targetCellWidth to info.targetCellHeight)
            assertEquals(AppWidgetProviderInfo.RESIZE_BOTH, info.resizeMode)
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
            WidgetPreset.STRIP to SizeF(152f, 48f),
            WidgetPreset.STRIP to SizeF(300f, 64f),
            WidgetPreset.NEXT to SizeF(104f, 100f),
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

    @Test fun tabletColumnsReserveTheSameSlotForTheSameTimeEvenOnQuietDays() = instrumentation.runOnMainSync {
        val size = SizeF(690f, 354f)
        val root = inflateWidget(draw(WidgetPreset.BOARD, size), size)
        val days = root.findViewById<ViewGroup>(R.id.digest_items)
        val mornings = List(6) { index ->
            val column = days.getChildAt(index).findViewById<ViewGroup>(R.id.digest_column)
            assertEquals(3, column.childCount)
            val first = column.getChildAt(0)
            assertEquals("08:00", first.findViewById<TextView>(R.id.digest_time).text)
            first.height
        }
        assertTrue(mornings.min() > 0 && mornings.max() - mornings.min() <= 1)
        assertEquals(1, widgetDescendants(days).count { it.id == R.id.digest_mark })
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
