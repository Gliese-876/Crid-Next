package cn.crid.next.ui

import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.shape.CornerBasedShape
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.Surface
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.composed
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.drawOutline
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.GraphicsLayerScope
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.layout.layout
import androidx.compose.ui.unit.dp
import com.kyant.backdrop.Backdrop
import kotlin.math.roundToInt

internal val LocalGlassWindow = staticCompositionLocalOf<GlassWindow?> { null }
internal val LocalGlassPanel = staticCompositionLocalOf { false }

/** Native dialogs can be launched by siblings (for example, course details and its
 * delete confirmation). Use display order, independently of who owns the state. */
internal class GlassWindows(activity: Backdrop) {
    val root = GlassWindow(this, opaque = true, paper = activity)
    private val overlays = mutableStateListOf<GlassWindow>()

    fun attach(window: GlassWindow) { overlays.add(window) }
    fun detach(window: GlassWindow) { overlays.remove(window) }

    fun below(window: GlassWindow): Backdrop = overlays.getOrNull(overlays.indexOf(window) - 1) ?: root

    fun needsCapture(window: GlassWindow): Boolean {
        if (window.popupReaders > 0) return true
        val index = overlays.indexOf(window)
        if (index < 0 && window !== root) return false
        for (i in index + 1 until overlays.size) {
            val above = overlays[i]
            if (above.materialReaders > 0) return true
            if (above.coversWindow) return false
            if (above.popupReaders > 0) return true
        }
        return false
    }
}

internal class GlassWindow(
    val windows: GlassWindows,
    val opaque: Boolean,
    paper: Backdrop,
) : Backdrop {
    var paper by mutableStateOf(paper)
    var coversWindow by mutableStateOf(opaque)
    var presentedScale by mutableStateOf<() -> Float>({ 1f })
    var capture by mutableStateOf<GlassBackdrop?>(null)
    var popupReaders by mutableIntStateOf(0)
        private set
    var materialReaders by mutableIntStateOf(0)
        private set
    var dim by mutableStateOf(Color.Transparent)
    override val isCoordinatesDependent = true

    @Composable
    fun sampleUnderlay() {
        DisposableEffect(this) {
            materialReaders++
            onDispose { materialReaders-- }
        }
    }

    @Composable
    fun sampleContents() {
        DisposableEffect(this) {
            popupReaders++
            onDispose { popupReaders-- }
        }
    }

    // The panel's own rays terminate in the already dimmed window underneath it.
    // The captured panel, including its ink, is used only by windows above it.
    val underlay: Backdrop = object : Backdrop {
        override val isCoordinatesDependent = true
        override fun DrawScope.drawBackdrop(density: Density, coordinates: LayoutCoordinates?, layerBlock: (GraphicsLayerScope.() -> Unit)?) {
            with(windows.below(this@GlassWindow)) { drawBackdrop(density, coordinates, layerBlock) }
            if (dim.alpha > 0f) drawContext.canvas.nativeCanvas.drawColor(dim.toArgb())
        }
    }

    override fun DrawScope.drawBackdrop(density: Density, coordinates: LayoutCoordinates?, layerBlock: (GraphicsLayerScope.() -> Unit)?) {
        val layer = capture
        if (!coversWindow || layer?.hasFrame != true) {
            with(if (coversWindow) paper else underlay) { drawBackdrop(density, coordinates, layerBlock) }
        }
        if (layer != null) with(layer) { drawBackdrop(density, coordinates, layerBlock) }
    }
}

@Composable
internal fun rememberGlassWindows(fallback: Backdrop): GlassWindows {
    val windows = remember { GlassWindows(fallback) }
    SideEffect { windows.root.paper = fallback }
    return windows
}

@Composable
internal fun rememberModalGlassWindow(opaque: Boolean): GlassWindow? {
    if (LocalLiquidGlassDark.current == null) return null
    val parent = LocalGlassWindow.current
    val page = LocalGlassPage.current ?: return null
    val windows = parent?.windows ?: rememberGlassWindows(page)
    val color = (LocalGlassWindowColors.current ?: MaterialTheme.colorScheme).surface
    val paper = remember(color) { SolidColorBackdrop(color) }
    val entry = remember(windows, opaque) { GlassWindow(windows, opaque, paper) }
    SideEffect { entry.paper = paper }
    DisposableEffect(entry) {
        windows.attach(entry)
        onDispose { windows.detach(entry) }
    }
    return entry
}

/** Materialize inside the native window that owns the draws (also for M3 sheets).
 * An ordinary screen with no translucent window above it allocates no capture layer. */
internal fun Modifier.asWindowSource(window: GlassWindow?): Modifier = if (window == null) this else composed {
    if (!window.windows.needsCapture(window)) return@composed this
    val layer = rememberGlassBackdrop()
    DisposableEffect(window, layer) {
        window.capture = layer
        onDispose { if (window.capture === layer) window.capture = null }
    }
    layer.capture(this)
}

@Composable
internal fun ModalGlassEnvironment(window: GlassWindow?, content: @Composable () -> Unit) {
    val colors = if (window == null) MaterialTheme.colorScheme else LocalGlassWindowColors.current ?: MaterialTheme.colorScheme
    val ink = if (window == null) LocalContentColor.current else colors.onSurface
    val paper = colors.surface
    MaterialTheme(colorScheme = colors) {
        CompositionLocalProvider(
            LocalGlassWindow provides window, LocalGlassWindowColors provides null,
            LocalGlassPage provides (window ?: LocalGlassPage.current),
            LocalGlassBackground provides if (window == null) null else remember(paper) { SolidColorBackdrop(paper) },
            LocalPageChromeAppearance provides null, LocalGlassPanel provides false,
            LocalContentColor provides ink, content = content,
        )
    }
}

/** Large reading panels retain their window polarity and use the denser material. */
@Composable
internal fun AppModalSurface(
    modifier: Modifier = Modifier,
    shape: Shape = RoundedCornerShape(28.dp),
    color: Color = MaterialTheme.colorScheme.surface,
    contentColor: Color = MaterialTheme.colorScheme.onSurface,
    tonalElevation: Dp = 0.dp,
    content: @Composable () -> Unit,
) {
    val window = LocalGlassWindow.current
    val dark = LocalLiquidGlassDark.current
    if (window == null || window.opaque || dark == null || shape !is CornerBasedShape) {
        Surface(modifier, shape = shape, color = color, contentColor = contentColor,
            tonalElevation = tonalElevation, content = content)
        return
    }
    val density = LocalDensity.current
    val safe = WindowInsets.safeDrawing
    val available = (LocalWindowInfo.current.containerSize.height - safe.getTop(density) - safe.getBottom(density)).coerceAtLeast(1)
    var height by remember { mutableIntStateOf(0) }
    val opacity = remember(window, available) {
        {
            val t = if (height == 0) 1f else ((height * window.presentedScale() / available - .62f) / .27f).coerceIn(0f, 1f)
            t * t * (3f - 2f * t)
        }
    }
    val glassVisible by remember(opacity) { derivedStateOf { opacity() < 1f } }
    val measured = modifier.onSizeChanged { height = it.height }
    Box(measured, propagateMinConstraints = true) {
        if (glassVisible) {
            window.sampleUnderlay()
            val behind = window.underlay
            val appearance = rememberGlassAppearance(behind, dark, allowPolarityChange = false)
            Box(Modifier.matchParentSize().opticalPixelSize(window)
                .liquidGlassSurface(behind, shape, dark, GlassMaterial.Menu, observeTouch = false, appearance = appearance))
        }
        val veil = if (!glassVisible) Modifier else Modifier.drawWithCache {
            val outline = shape.createOutline(size, layoutDirection, this)
            onDrawBehind {
                val alpha = opacity()
                if (alpha > 0f) drawOutline(outline, color, alpha)
            }
        }
        Surface(veil, shape = shape, color = if (glassVisible) Color.Transparent else color, contentColor = contentColor) {
            CompositionLocalProvider(LocalGlassPanel provides glassVisible,
                LocalGlassBackground provides remember(color) { SolidColorBackdrop(color) }, content = content)
        }
    }
}

/** A 48dp source morphing into a 400dp panel should trace the 48dp image at its
 * native pixel density. Only this background changes measurement, never the form. */
private fun Modifier.opticalPixelSize(window: GlassWindow) = layout { measurable, constraints ->
    val w = constraints.maxWidth
    val h = constraints.maxHeight
    val scale = window.presentedScale().coerceAtLeast(.01f)
    val width = (w * scale).roundToInt().coerceAtLeast(1)
    val height = (h * scale).roundToInt().coerceAtLeast(1)
    val child = measurable.measure(Constraints.fixed(width, height))
    layout(w, h) {
        child.placeWithLayer(0, 0) {
            transformOrigin = TransformOrigin(0f, 0f)
            scaleX = w.toFloat() / width
            scaleY = h.toFloat() / height
        }
    }
}
