package cn.crid.next.ui

import android.os.Build
import android.os.PowerManager
import android.os.SystemClock
import android.view.View
import android.view.ViewTreeObserver
import android.view.WindowManager
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.FrameRateCategory
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.node.ModifierNodeElement
import androidx.compose.ui.node.requireView
import androidx.compose.ui.platform.InspectorInfo
import androidx.compose.ui.preferredFrameRate

/** Compose scales its animations automatically. Direct manipulation, shaders
 * and predictive back previews also need the current system preference. */
internal val LocalMotionEnabled = staticCompositionLocalOf { true }

@Composable
internal fun AppMotionHost(content: @Composable () -> Unit) {
    val scale = rememberCoroutineScope().coroutineContext[MotionDurationScale]
    val enabled = (scale?.scaleFactor ?: 1f) > 0f
    CompositionLocalProvider(LocalMotionEnabled provides enabled) {
        Box(Modifier.fillMaxSize().motionFrameRate(), propagateMinConstraints = true) { content() }
    }
}

/** A draw-time hint lets the device choose a supported rate. Idle views
 * never post frames and no display mode is pinned to a fixed frequency. */
@Composable
internal fun Modifier.motionFrameRate(): Modifier =
    when {
        !LocalMotionEnabled.current -> this
        Build.VERSION.SDK_INT >= 35 -> preferredFrameRate(FrameRateCategory.High)
        else -> then(LegacyRateHint)
    }

// Android 13–14 lack View.requestedFrameRate. Only vote for a seamless
// alternative on consecutive draws, and release it when the window is idle.
private data object LegacyRateHint : ModifierNodeElement<WindowRateHint>() {
    override fun create() = WindowRateHint()
    override fun update(node: WindowRateHint) = Unit
    override fun InspectorInfo.inspectableProperties() { name = "motionFrameRate" }
}

private class WindowRateHint : Modifier.Node(), ViewTreeObserver.OnPreDrawListener, Runnable {
    private var lastDraw = 0L
    private var requested = 0f
    private var available = 0f
    private var pending = false
    private var root: View? = null

    override fun onAttach() {
        val view = requireView()
        val mode = view.display?.mode ?: return
        val alternative = mode.alternativeRefreshRates.maxOrNull() ?: return
        available = maxOf(mode.refreshRate, alternative)
        if (available <= 60f) return
        root = view.rootView
        view.viewTreeObserver.addOnPreDrawListener(this)
    }

    override fun onPreDraw(): Boolean {
        val now = SystemClock.uptimeMillis()
        if (!pending && now - lastDraw in 1..45) {
            pending = root?.post(this) == true
        }
        lastDraw = now
        return true
    }

    override fun run() {
        pending = false
        val view = root ?: return
        val delay = 160L - (SystemClock.uptimeMillis() - lastDraw)
        if (delay <= 0 || !view.isAttachedToWindow || !view.isShown || !view.hasWindowFocus()) {
            reset(view)
            return
        }
        if (requested == 0f) {
            val params = view.layoutParams as? WindowManager.LayoutParams ?: return
            if (params.preferredRefreshRate != 0f || params.preferredDisplayModeId != 0 ||
                view.context.getSystemService(PowerManager::class.java).isPowerSaveMode) return
            params.preferredRefreshRate = available
            view.context.getSystemService(WindowManager::class.java).updateViewLayout(view, params)
            requested = available
        }
        pending = view.postDelayed(this, delay)
    }

    private fun reset(view: View) {
        val params = view.layoutParams as? WindowManager.LayoutParams
        if (requested > 0f && params?.preferredRefreshRate == requested) {
            params.preferredRefreshRate = 0f
            if (view.isAttachedToWindow) {
                view.context.getSystemService(WindowManager::class.java).updateViewLayout(view, params)
            }
        }
        requested = 0f
    }

    override fun onDetach() {
        root?.let { view ->
            view.viewTreeObserver.takeIf { it.isAlive }?.removeOnPreDrawListener(this)
            view.removeCallbacks(this)
            reset(view)
        }
        root = null
        lastDraw = 0
        pending = false
    }
}
