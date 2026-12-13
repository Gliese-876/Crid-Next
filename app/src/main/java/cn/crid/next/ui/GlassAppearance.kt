package cn.crid.next.ui

import android.os.SystemClock
import android.view.ViewTreeObserver
import androidx.compose.animation.core.CubicBezierEasing
import androidx.compose.animation.core.animate
import androidx.compose.animation.core.tween
import androidx.compose.foundation.shape.CornerBasedShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.State
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.structuralEqualityPolicy
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalGraphicsContext
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import com.kyant.backdrop.Backdrop
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.withContext
import kotlin.math.abs
import kotlin.math.roundToInt

@Stable
internal class GlassAppearance(
    initialDark: Boolean,
    private val allowPolarityChange: Boolean = true,
    private val currentSource: State<Backdrop?>? = null,
) {
    internal val source: Backdrop? get() = currentSource?.value
    internal var targetDark by mutableStateOf(initialDark)
        private set
    var darkness by mutableFloatStateOf(if (initialDark) 1f else 0f)
        internal set
    private var inkCrossover by mutableFloatStateOf(.5f)
    val dark by derivedStateOf { darkness >= inkCrossover }
    // High-contrast ink switches directly, so its backing must switch on the
    // same frame instead of pausing at a midtone.
    fun surfaceDarkness(contrast: Float): Float = if (contrast < .5f) darkness else if (dark) 1f else 0f

    val inkProgress: Float
        get() = if (darkness <= inkCrossover) {
            .5f * darkness / inkCrossover
        } else {
            .5f + .5f * (darkness - inkCrossover) / (1f - inkCrossover)
        }
    var detail by mutableFloatStateOf(0f)
        internal set
    var targetDetail by mutableFloatStateOf(0f)
        private set
    // A single dividing line can occupy one half of the sample grid. Reserve
    // stronger diffusion for repeated edges, such as rows of text or a timetable.
    val diffusionLevel by derivedStateOf(structuralEqualityPolicy()) {
        when {
            detail >= .85f -> 2
            detail >= .60f -> 1
            else -> 0
        }
    }

    internal fun update(brightness: Float, variation: Float) {
        // Mixed midtones keep the current appearance while a boundary passes
        // under the control. One isolated glyph cannot reverse the whole group.
        if (allowPolarityChange) {
            // On black, the material reaches midgray earlier in the fade than
            // it does on white. Switch all foreground ink at the same contrast
            // crossover; quantize small fluctuations from the underlying page.
            inkCrossover = .30f + (brightness.coerceIn(0f, 1f) * 12f).roundToInt() / 24f
            if (brightness < .39f) targetDark = true
            if (brightness > .56f) targetDark = false
        }
        targetDetail = (variation.coerceIn(0f, 1f) * 8f).roundToInt() / 8f
    }
}

private fun luminance(argb: Int): Float =
    (.2126f * (argb ushr 16 and 255) + .7152f * (argb ushr 8 and 255) + .0722f * (argb and 255)) / 255f

@Composable
internal fun rememberGlassAppearance(backdrop: Backdrop?, fallbackDark: Boolean, allowPolarityChange: Boolean = true): GlassAppearance {
    val currentSource = rememberUpdatedState(backdrop)
    val appearance = remember(fallbackDark, allowPolarityChange) {
        GlassAppearance(fallbackDark, allowPolarityChange, currentSource).apply {
            if (backdrop is SolidColorBackdrop) {
                update(luminance(backdrop.color.toArgb()), 0f)
                darkness = if (targetDark) 1f else 0f
            }
        }
    }
    // A scrolled list can give way to bare paper within one frame. Its
    // sampling target changes immediately, but its existing tint must settle.
    LaunchedEffect(backdrop, appearance) {
        if (backdrop is SolidColorBackdrop) appearance.update(luminance(backdrop.color.toArgb()), 0f)
    }
    val target = if (appearance.targetDark) 1f else 0f
    LaunchedEffect(appearance, target) {
        if (appearance.darkness != target) {
            animate(appearance.darkness, target, animationSpec = tween(1150, easing = AppearanceEasing)) { value, _ ->
                appearance.darkness = value
            }
        }
    }
    // Pixel readback may finish well after the first frame or halfway through
    // a previous adjustment. Start each change at the currently drawn shadow.
    LaunchedEffect(appearance) {
        snapshotFlow { appearance.targetDetail }.collectLatest { measured ->
            if (appearance.detail != measured) {
                animate(appearance.detail, measured, animationSpec = tween(240)) { value, _ ->
                    appearance.detail = value
                }
            }
        }
    }
    return appearance
}

private val Grid = IntSize(12, 6)
private const val SampleIntervalMs = 140L
// The isolated lens in WWDC25 session 219 takes about .7 s to move between
// 10% and 90% of its settled brightness. A smoothstep of this duration matches.
private val AppearanceEasing = CubicBezierEasing(1f / 3f, 0f, 2f / 3f, 1f)

/** Reads a miniature render of this control's unfiltered scene, before its own glass or ink. */
@Composable
internal fun Modifier.observeGlassScene(
    backdrop: Backdrop,
    appearance: GlassAppearance,
    shape: CornerBasedShape,
    aperture: (Density.(Size, LayoutDirection) -> Rect)?,
): Modifier {
    if (backdrop is SolidColorBackdrop) return this
    val view = LocalView.current
    val context = LocalGraphicsContext.current
    val density = LocalDensity.current
    val layoutDirection = LocalLayoutDirection.current
    val currentShape by rememberUpdatedState(shape)
    val currentAperture by rememberUpdatedState(aperture)
    var target by remember { mutableStateOf<LayoutCoordinates?>(null) }
    LaunchedEffect(view, context, backdrop, appearance, density, layoutDirection) {
        val observer = view.viewTreeObserver
        val draws = Channel<Unit>(Channel.CONFLATED)
        val listener = ViewTreeObserver.OnDrawListener { draws.trySend(Unit) }
        var layer: GraphicsLayer? = null
        var buffer: GlassSampleBuffer? = null
        val luminances = FloatArray(Grid.width * Grid.height)
        observer.addOnDrawListener(listener)
        draws.trySend(Unit)
        try {
            withContext(Dispatchers.Main.immediate) {
                var nextSample = 0L
                for (draw in draws) {
                    // Sample after the View draw completes, and coalesce input received
                    // while scrolling. A stationary window schedules no more samples.
                    delay((nextSample - SystemClock.uptimeMillis()).coerceAtLeast(1L))
                    draws.tryReceive()
                    val coords = target?.takeIf { it.isAttached } ?: continue
                    if (!view.isShown) continue
                    val size = Size(coords.size.width.toFloat(), coords.size.height.toFloat())
                    val extent = currentAperture?.invoke(density, size, layoutDirection) ?: Rect(Offset.Zero, size)
                    val window = coords.boundsInWindow()
                    if (window.isEmpty || extent.isEmpty) continue
                    // Keep all four corners for rotated controls, without boxing
                    // the points in a collection for each readback.
                    val a = coords.windowToLocal(window.topLeft)
                    val b = coords.windowToLocal(window.topRight)
                    val c = coords.windowToLocal(window.bottomLeft)
                    val d = coords.windowToLocal(window.bottomRight)
                    val visible = Rect(
                        minOf(minOf(a.x, b.x), minOf(c.x, d.x)), minOf(minOf(a.y, b.y), minOf(c.y, d.y)),
                        maxOf(maxOf(a.x, b.x), maxOf(c.x, d.x)), maxOf(maxOf(a.y, b.y), maxOf(c.y, d.y)),
                    )
                    val area = extent.intersect(visible)
                    if (area.isEmpty) continue
                    val outline = currentShape.createOutline(extent.size, layoutDirection, density)
                    val rounded = (outline as? Outline.Rounded)?.roundRect
                    // Offscreen pager neighbours need neither a display list nor a readback surface.
                    val sampleLayer = layer ?: context.createGraphicsLayer().also { layer = it }
                    sampleLayer.record(density, layoutDirection, Grid) {
                        withTransform({
                            scale(Grid.width / area.width, Grid.height / area.height, Offset.Zero)
                            translate(-area.left, -area.top)
                        }) { with(backdrop) { drawBackdrop(density, coords, null) } }
                    }
                    val samples = withContext(Dispatchers.Default) {
                        val targetBuffer = buffer ?: GlassSampleBuffer(Grid).also { buffer = it }
                        targetBuffer.read(sampleLayer)
                    }
                    if (samples != null) {
                        for (i in samples.indices) {
                            val point = Offset(area.left + (i % Grid.width + .5f) * area.width / Grid.width,
                                area.top + (i / Grid.width + .5f) * area.height / Grid.height)
                            if (rounded != null && !rounded.contains(point - extent.topLeft)) samples[i] = 0
                        }
                        updateGlassAppearance(appearance, samples, luminances)
                    }
                    nextSample = SystemClock.uptimeMillis() + SampleIntervalMs
                }
            }
        } finally {
            if (observer.isAlive) observer.removeOnDrawListener(listener)
            draws.close()
            buffer?.close()
            layer?.let(context::releaseGraphicsLayer)
        }
    }
    return onGloballyPositioned { target = it }
}

private fun updateGlassAppearance(appearance: GlassAppearance, pixels: IntArray, luma: FloatArray) {
    var total = 0f
    var count = 0
    var horizontal = 0f
    var vertical = 0f
    var pairs = 0
    for (i in pixels.indices) {
        if ((pixels[i] ushr 24) < 128) continue
        val value = luminance(pixels[i])
        luma[i] = value
        total += value
        count++
        if (i % Grid.width > 0 && (pixels[i - 1] ushr 24) >= 128) {
            horizontal += abs(value - luma[i - 1])
            pairs++
        }
        if (i >= Grid.width && (pixels[i - Grid.width] ushr 24) >= 128) {
            vertical += abs(value - luma[i - Grid.width])
            pairs++
        }
    }
    if (count >= Grid.width && pairs > 0) {
        val contrast = (horizontal + vertical) / pairs * 6f
        // Rows of type and column rules can vary along just one axis. Averaging
        // across both axes dilutes those edges. Ignore the first full light-to-dark
        // transition per scanline so a single boundary retains its original blur.
        val transitions = maxOf(horizontal / Grid.height, vertical / Grid.width)
        appearance.update(total / count, maxOf(contrast, transitions - 1f))
    }
}
