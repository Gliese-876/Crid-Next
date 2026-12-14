package cn.crid.next.ui

import android.app.UiModeManager
import android.os.Build
import android.view.accessibility.AccessibilityManager
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.IconButton
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.State
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.GraphicsLayerScope
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.nativeCanvas
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.Matrix
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.findRootCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.dp
import com.kyant.backdrop.Backdrop
import android.view.ViewTreeObserver
import java.util.WeakHashMap

// Scrollable pages keep their final item clear of the floating navigation at the end of a scroll.
internal val LocalFloatingNavigationPadding = staticCompositionLocalOf { 0.dp }
internal val LocalGlassBackground = staticCompositionLocalOf<Backdrop?> { null }
internal val LocalGlassPage = staticCompositionLocalOf<Backdrop?> { null }
private val LocalToolbarGroup = staticCompositionLocalOf { false }
internal val LocalLiquidGlassDark = staticCompositionLocalOf<Boolean?> { null }
internal val LocalGlassContrast = staticCompositionLocalOf { 0f }
internal val LocalGlassTintAmount = compositionLocalOf { 0f }

@Composable
internal fun glassContrastPreference(enabled: Boolean): Float {
    if (!enabled || Build.VERSION.SDK_INT < 34) return 0f
    val context = LocalContext.current
    // Outlined text is independent of the system palette's contrast setting.
    // Match the backing of our custom-drawn controls to that preference too.
    if (Build.VERSION.SDK_INT >= 36) {
        val accessibility = remember(context) { context.getSystemService(AccessibilityManager::class.java) }
        if (accessibility != null) {
            var outlined by remember(accessibility) { mutableStateOf(accessibility.isHighContrastTextEnabled) }
            DisposableEffect(accessibility) {
                val listener = AccessibilityManager.HighContrastTextStateChangeListener { outlined = it }
                accessibility.addHighContrastTextStateChangeListener(context.mainExecutor, listener)
                outlined = accessibility.isHighContrastTextEnabled
                onDispose { accessibility.removeHighContrastTextStateChangeListener(listener) }
            }
            if (outlined) return 1f
        }
    }
    val manager = remember(context) { context.getSystemService(UiModeManager::class.java) } ?: return 0f
    var contrast by remember(manager) { mutableFloatStateOf(manager.contrast) }
    DisposableEffect(manager) {
        val listener = UiModeManager.ContrastChangeListener { contrast = it }
        manager.addContrastChangeListener(context.mainExecutor, listener)
        contrast = manager.contrast
        onDispose { manager.removeContrastChangeListener(listener) }
    }
    return contrast.coerceIn(0f, 1f)
}

@Composable
internal fun rememberGlassBackdrop(crossWindow: Boolean = true): GlassBackdrop {
    val layer = rememberGraphicsLayer()
    val backdrop = remember(layer) { GlassBackdrop(layer) }
    // The renderer already tracks dependencies within one window. Only a
    // separate dialog or popup needs an explicit signal on each source frame.
    if (!crossWindow) return backdrop
    val view = LocalView.current
    DisposableEffect(view, backdrop) {
        val observer = view.viewTreeObserver
        val listener = ViewTreeObserver.OnDrawListener { backdrop.onSourceFrame() }
        observer.addOnDrawListener(listener)
        onDispose { if (observer.isAlive) observer.removeOnDrawListener(listener) }
    }
    return backdrop
}

internal class SolidColorBackdrop(val color: Color) : Backdrop {
    val argb = color.toArgb()
    override val isCoordinatesDependent = false
    override fun DrawScope.drawBackdrop(density: Density, coordinates: LayoutCoordinates?, layerBlock: (GraphicsLayerScope.() -> Unit)?) {
        // Fill the clip, including the extra pixels sampled by oblique rays.
        drawContext.canvas.nativeCanvas.drawColor(argb)
    }
}

/** A shared display list. Only the small area sampled by a glass surface is filtered. */
@Stable
internal class GlassBackdrop(private val layer: GraphicsLayer) : Backdrop {
    val hasFrame: Boolean get() = sourceCoordinates?.isAttached == true && layer.size.width > 0 && layer.size.height > 0
    private var sourceCoordinates by mutableStateOf<LayoutCoordinates?>(null)
    private val externalTargets by lazy(LazyThreadSafetyMode.NONE) { WeakHashMap<LayoutCoordinates, Unit>() }
    private val externalFrame = mutableIntStateOf(0)
    private var sourceFrame = 0

    // A Popup/Dialog has its own renderer. Updating the Activity's RenderNode doesn't
    // schedule a frame there, particularly when only a nested page layer redraws.
    fun onSourceFrame() {
        if (externalTargets.isEmpty()) return
        externalTargets.keys.removeAll { !it.isAttached }
        if (externalTargets.isNotEmpty()) externalFrame.intValue = ++sourceFrame
    }

    override val isCoordinatesDependent = true

    fun capture(modifier: Modifier): Modifier = modifier
        .onGloballyPositioned { sourceCoordinates = it }
        .drawWithContent {
            layer.record { this@drawWithContent.drawContent() }
            drawLayer(layer)
        }

    private val matrix = Matrix()

    override fun DrawScope.drawBackdrop(density: Density, coordinates: LayoutCoordinates?, layerBlock: (GraphicsLayerScope.() -> Unit)?) {
        val source = sourceCoordinates?.takeIf { it.isAttached } ?: return
        val target = coordinates?.takeIf { it.isAttached } ?: return
        matrix.reset()
        if (source.findRootCoordinates() === target.findRootCoordinates()) {
            target.transformFrom(source, matrix)
        } else {
            externalTargets[target] = Unit
            // Reading inside the destination's record block invalidates only its drawing.
            @Suppress("UNUSED_VARIABLE") val frame = externalFrame.intValue
            // Popup windows have their own layout roots. Convert the origin and the
            // two axes via screen space so scale/stretch stays registered as well.
            fun inTarget(point: Offset) = target.screenToLocal(source.localToScreen(point))
            val origin = inTarget(Offset.Zero)
            val x = (inTarget(Offset(64f, 0f)) - origin) / 64f
            val y = (inTarget(Offset(0f, 64f)) - origin) / 64f
            if (!origin.x.isFinite() || !x.x.isFinite() || !y.y.isFinite()) return
            matrix[0, 0] = x.x
            matrix[0, 1] = x.y
            matrix[1, 0] = y.x
            matrix[1, 1] = y.y
            matrix[3, 0] = origin.x
            matrix[3, 1] = origin.y
        }
        withTransform({ transform(matrix) }) { drawLayer(layer) }
    }
}

// A menu opened from an inverted toolbar still belongs to the window's original palette.
internal val LocalGlassWindowColors = staticCompositionLocalOf<ColorScheme?> { null }

@Composable
internal fun rememberGlassInk(appearance: GlassAppearance, windowDark: Boolean, window: ColorScheme): State<ColorScheme> {
    val strongContrast = LocalGlassContrast.current >= .5f
    return remember(appearance, windowDark, window, strongContrast) {
        val opposite = cridColorScheme(!windowDark).withLiquidGlassColors(!windowDark)
        val light = if (windowDark) opposite else window
        val dark = if (windowDark) window else opposite
        derivedStateOf {
            val ink = appearance.inkProgress
            when {
                strongContrast -> if (appearance.dark) dark else light
                ink <= 0f -> light
                ink >= 1f -> dark
                else -> (if (appearance.dark) dark else light).copy(
                    onSurface = lerp(light.onSurface, dark.onSurface, ink),
                    onSurfaceVariant = lerp(light.onSurfaceVariant, dark.onSurfaceVariant, ink),
                    primary = lerp(light.primary, dark.primary, ink),
                )
            }
        }
    }
}

@Composable
internal fun GlassContentColors(appearance: GlassAppearance, windowDark: Boolean, content: @Composable () -> Unit) {
    val window = LocalGlassWindowColors.current ?: MaterialTheme.colorScheme
    val colors by rememberGlassInk(appearance, windowDark, window)
    MaterialTheme(colorScheme = colors) {
        CompositionLocalProvider(LocalGlassWindowColors provides window, LocalContentColor provides colors.onSurface,
            content = content)
    }
}

@Composable
internal fun RowScope.PageToolbarActions(menuSource: GlassMenuSource? = null,
    shadowProfile: GlassShadowProfile = GlassShadowProfile.Default, content: @Composable RowScope.() -> Unit) {
    val dark = LocalLiquidGlassDark.current
    val background = LocalGlassBackground.current
    if (dark == null || background == null || LocalGlassPanel.current) {
        content()
        return
    }
    val frame = Modifier.alignBy { it.measuredHeight / 2 }
    val appearance = LocalPageChromeAppearance.current ?: rememberGlassAppearance(background, dark)
    val contracting = menuSource?.takeIf { it.progress != null }
    Row((menuSource?.trackGroup(frame, LocalView.current) ?: frame)
        .liquidGlassSurface(background, CircleShape, dark, aperture = contracting?.sourceAperture,
            appearance = appearance, shadowProfile = shadowProfile)
        .then(contracting?.contractGlyphs() ?: Modifier)
        .padding(horizontal = 2.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(2.dp)) {
        GlassContentColors(appearance, dark) {
            CompositionLocalProvider(LocalToolbarGroup provides true) { content() }
        }
    }
}

@Composable
internal fun PageToolbarButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    content: @Composable () -> Unit,
) {
    val dark = LocalLiquidGlassDark.current
    val background = LocalGlassBackground.current
    val click = if (dark == null) hapticClick(onClick) else glassAction(onClick)
    if (dark == null || background == null || LocalToolbarGroup.current || LocalGlassPanel.current) {
        IconButton(onClick = click, modifier = modifier, enabled = enabled, content = content)
        return
    }

    // The optical circle is smaller than the accessible hit target.
    val touch = rememberGlassTouch()
    val appearance = rememberGlassAppearance(background, dark)
    val target = if (enabled) modifier.glassTouch(touch) else modifier
    IconButton(onClick = click, modifier = target, enabled = enabled) {
        Box(Modifier.size(42.dp)
            .liquidGlassSurface(background, CircleShape, dark, touch = touch, observeTouch = false,
                appearance = appearance), contentAlignment = Alignment.Center) {
            GlassContentColors(appearance, dark, content)
        }
    }
}
