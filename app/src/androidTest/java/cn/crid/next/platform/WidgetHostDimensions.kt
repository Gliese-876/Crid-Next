package cn.crid.next.platform

import android.appwidget.AppWidgetHostView
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.os.SystemClock
import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.view.ViewGroup
import android.widget.FrameLayout
import android.widget.ListView
import android.widget.RemoteViews
import android.widget.TextView
import androidx.test.core.app.ActivityScenario
import androidx.test.platform.app.InstrumentationRegistry
import cn.crid.next.MainActivity
import cn.crid.next.R
import java.io.File
import java.time.LocalDate
import kotlin.math.roundToInt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue

// RemoteViews rounds dimensions to the nearest pixel. Truncating the host's dimensions
// would clip a 180 dp square by one pixel on a 420 dpi display (472.5 rounds to 473).
internal fun View.widgetPixels(dp: Float): Int =
    TypedValue.applyDimension(TypedValue.COMPLEX_UNIT_DIP, dp, resources.displayMetrics).roundToInt()

internal fun View.widgetLayoutParams(size: SizeF) =
    FrameLayout.LayoutParams(widgetPixels(size.width), widgetPixels(size.height))

internal fun View.measureWidgetHost(size: SizeF) {
    val width = widgetPixels(size.width)
    val height = widgetPixels(size.height)
    measure(View.MeasureSpec.makeMeasureSpec(width, View.MeasureSpec.EXACTLY),
        View.MeasureSpec.makeMeasureSpec(height, View.MeasureSpec.EXACTLY))
    layout(0, 0, width, height)
}

/** Use a real host so collections, updates and size changes use framework behavior. */
internal fun inflateWidget(remote: RemoteViews, size: SizeF,
    renderContext: Context = InstrumentationRegistry.getInstrumentation().targetContext): View {
    val host = AppWidgetHostView(renderContext)
    val root = remote.apply(renderContext, host)
    host.addView(root, FrameLayout.LayoutParams(ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT))
    host.measureWidgetHost(size)
    return root
}

internal fun widgetViewport(root: View): ViewGroup {
    val compact = root.findViewById<ViewGroup>(R.id.widget_compact)
    return if (compact.visibility == View.VISIBLE) compact else root.findViewById(R.id.widget_list)
}

internal fun widgetCollectionRows(list: ViewGroup): List<View> {
    if (list !is ListView) return List(list.childCount) { list.getChildAt(it) }
    val adapter = requireNotNull(list.adapter) { "RemoteCollectionItems did not install an adapter" }
    return List(adapter.count) { index ->
        adapter.getView(index, null, list).also { row ->
            row.measure(View.MeasureSpec.makeMeasureSpec((list.width - list.paddingLeft - list.paddingRight)
                .coerceAtLeast(1), View.MeasureSpec.EXACTLY),
                View.MeasureSpec.makeMeasureSpec(0, View.MeasureSpec.UNSPECIFIED))
            row.layout(0, 0, row.measuredWidth, row.measuredHeight)
        }
    }
}

internal fun widgetRows(root: View): List<View> = widgetCollectionRows(widgetViewport(root))

internal fun widgetDescendants(view: View): List<View> = buildList {
    if (view.visibility != View.VISIBLE) return@buildList
    add(view)
    if (view is ViewGroup) repeat(view.childCount) { addAll(widgetDescendants(view.getChildAt(it))) }
}

internal fun widgetTexts(view: View) = widgetDescendants(view).filterIsInstance<TextView>().map { it.text.toString() }

internal fun awaitWidgetIntent(scenario: ActivityScenario<MainActivity>, route: String, date: LocalDate, label: String = "PendingIntent") {
    val deadline = SystemClock.uptimeMillis() + 5_000
    var actualRoute: String? = null
    var actualDate: String? = null
    do {
        InstrumentationRegistry.getInstrumentation().waitForIdleSync()
        scenario.onActivity {
            actualRoute = it.intent.getStringExtra("route")
            actualDate = it.intent.getStringExtra("date")
        }
        if (actualRoute == route && actualDate == date.toString()) return
        SystemClock.sleep(30)
    } while (SystemClock.uptimeMillis() < deadline)
    assertEquals("$label route", route, actualRoute)
    assertEquals("$label date", date.toString(), actualDate)
}

internal fun captureWidget(root: View, name: String, folder: String, diagnostics: String? = null) {
    val context = InstrumentationRegistry.getInstrumentation().targetContext
    val directory = File(requireNotNull(context.getExternalFilesDir(null)), folder)
    assertTrue(directory.isDirectory || directory.mkdirs())
    val bitmap = Bitmap.createBitmap(root.width, root.height, Bitmap.Config.ARGB_8888)
    try {
        root.draw(Canvas(bitmap))
        File(directory, "$name.png").outputStream().use { assertTrue(bitmap.compress(Bitmap.CompressFormat.PNG, 100, it)) }
    } finally { bitmap.recycle() }
    val list = widgetViewport(root)
    File(directory, "$name.txt").writeText(diagnostics ?: buildString {
        appendLine("pixels=${root.width}x${root.height}")
        appendLine("density=${root.resources.displayMetrics.density}")
        appendLine("fontScale=${root.resources.configuration.fontScale}")
        appendLine("collectionRows=${if (list is ListView) list.adapter.count else list.childCount}")
        appendLine("headingHeightPx=${root.findViewById<View>(R.id.widget_heading).height};listHeightPx=${list.height}")
        appendLine("visibleChildren=${list.childCount}")
        appendLine("visibleText=${widgetTexts(list).joinToString(" | ")}")
        for (nameView in widgetDescendants(list).filterIsInstance<TextView>().filter { it.id == R.id.widget_course_name }) {
            val layout = nameView.layout ?: continue
            appendLine("name=${nameView.text};widthPx=${nameView.width};heightPx=${nameView.height};" +
                "lineHeightPx=${nameView.lineHeight};cardHeightPx=${(nameView.parent.parent as View).height};" +
                "lines=${layout.lineCount};ellipsis=${(0 until layout.lineCount).sumOf(layout::getEllipsisCount)}")
        }
    })
}
