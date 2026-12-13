package cn.crid.next.platform

import android.util.SizeF
import android.util.TypedValue
import android.view.View
import android.widget.FrameLayout
import kotlin.math.roundToInt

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
