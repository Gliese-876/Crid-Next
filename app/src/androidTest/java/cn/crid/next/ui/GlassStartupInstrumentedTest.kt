package cn.crid.next.ui

import android.graphics.Bitmap
import android.graphics.Rect
import android.os.Handler
import android.os.Looper
import android.view.PixelCopy
import android.view.ViewTreeObserver
import android.view.Window
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.ComposeView
import androidx.compose.ui.unit.dp
import androidx.test.core.app.ActivityScenario
import cn.crid.next.MainActivity
import com.kyant.backdrop.backdrops.rememberCombinedBackdrop
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.math.abs
import kotlin.math.roundToInt
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class GlassStartupInstrumentedTest {
    /** Keep the first submitted application buffer available until PixelCopy has read it. */
    @Test fun firstFrameContainsTheToolbarGlassTrayAndSelectedCapsule() {
        ActivityScenario.launch(MainActivity::class.java).use { scenario ->
            lateinit var view: ComposeView
            lateinit var window: Window
            lateinit var gate: ViewTreeObserver.OnPreDrawListener
            lateinit var toolbar: Rect
            lateinit var navigation: Rect
            val submitted = CountDownLatch(1)
            val holding = AtomicBoolean(true)
            scenario.onActivity { activity ->
                window = activity.window
                view = ComposeView(activity)
                val paper = Color(0xffe4e4e4)
                view.setContent {
                    val page = rememberGlassBackdrop()
                    val base = remember { SolidColorBackdrop(paper) }
                    val scene = rememberCombinedBackdrop(base, page)
                    MaterialTheme(colorScheme = cridColorScheme(false).withLiquidGlassColors(false)) {
                        CompositionLocalProvider(LocalGlassBackground provides scene, LocalLiquidGlassDark provides false,
                            LocalGlassMotion provides remember { GlassMotion(false) }) {
                            Box(Modifier.fillMaxSize().background(paper)) {
                                Box(page.capture(Modifier.matchParentSize()).drawBehind {
                                    drawRect(Color(0xff8ab6dc), Offset(size.width / 2, 0f), Size(size.width / 2, size.height))
                                })
                                Row(Modifier.align(Alignment.TopCenter).padding(top = 72.dp)) {
                                    PageToolbarActions(remember { GlassMenuSource() }) {
                                        Spacer(Modifier.size(132.dp, 48.dp).onGloballyPositioned { toolbar = it.boundsInWindow().pixels() })
                                    }
                                }
                                CridBottomNavigation(listOf("today" to "Today", "week" to "Week", "plans" to "Plans",
                                    "settings" to "Settings"), "week", { 1f }, {},
                                    Modifier.align(Alignment.BottomCenter).onGloballyPositioned { navigation = it.boundsInWindow().pixels() },
                                    backdrop = scene)
                            }
                        }
                    }
                }
                activity.setContentView(view)
                var firstDraw = true
                gate = ViewTreeObserver.OnPreDrawListener {
                    if (firstDraw) {
                        firstDraw = false
                        view.viewTreeObserver.registerFrameCommitCallback { submitted.countDown() }
                        true
                    } else !holding.get()
                }
                view.viewTreeObserver.addOnPreDrawListener(gate)
            }
            val first = try {
                assertTrue("First app frame was not submitted", submitted.await(8, TimeUnit.SECONDS))
                copyWindow(window)
            } finally {
                holding.set(false)
                scenario.onActivity { view.viewTreeObserver.removeOnPreDrawListener(gate); view.invalidate() }
            }
            try {
                repeat(3) {
                    val next = CountDownLatch(1)
                    scenario.onActivity {
                        view.viewTreeObserver.registerFrameCommitCallback { next.countDown() }
                        view.invalidate()
                    }
                    assertTrue(next.await(5, TimeUnit.SECONDS))
                }
                val settled = copyWindow(window)
                try {
                    assertSameMaterial("Toolbar", toolbar, first, settled)
                    assertSameMaterial("Tab tray and selection", navigation, first, settled)
                } finally { settled.recycle() }
            } finally { first.recycle() }
        }
    }

    private fun androidx.compose.ui.geometry.Rect.pixels() =
        Rect(left.roundToInt(), top.roundToInt(), right.roundToInt(), bottom.roundToInt())

    private fun copyWindow(window: Window): Bitmap {
        val bitmap = Bitmap.createBitmap(window.decorView.width, window.decorView.height, Bitmap.Config.ARGB_8888)
        val copied = CountDownLatch(1)
        var status = PixelCopy.ERROR_UNKNOWN
        PixelCopy.request(window, bitmap, { status = it; copied.countDown() }, Handler(Looper.getMainLooper()))
        assertTrue(copied.await(5, TimeUnit.SECONDS))
        assertEquals(PixelCopy.SUCCESS, status)
        return bitmap
    }

    private fun assertSameMaterial(name: String, bounds: Rect, first: Bitmap, settled: Bitmap) {
        var changed = 0
        for (y in bounds.top until bounds.bottom) for (x in bounds.left until bounds.right) {
            val a = android.graphics.Color.green(first.getPixel(x, y))
            val b = android.graphics.Color.green(settled.getPixel(x, y))
            if (abs(a - b) > 5) changed++
        }
        val fraction = changed.toFloat() / (bounds.width() * bounds.height())
        android.util.Log.i("GlassStartupTest", "$name changed by more than five levels at ${fraction * 100}% of pixels")
        assertTrue("$name appeared after the first frame ($fraction)", fraction < .01f)
    }
}
