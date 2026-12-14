package cn.crid.next.ui

import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.rememberTransition
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CornerSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MenuDefaults
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.BlurEffect
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.TileMode
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties
import kotlin.math.roundToInt

@Composable
internal fun AnimatedOverflowMenu(
    expanded: Boolean,
    onDismissRequest: () -> Unit,
    onClosed: () -> Unit,
    modifier: Modifier = Modifier,
    source: GlassMenuSource? = null,
    content: @Composable ColumnScope.(canScrub: Boolean) -> Unit,
) {
    val hostWindow = LocalGlassWindow.current
    val backdrop = hostWindow ?: LocalGlassPage.current
    val dark = LocalLiquidGlassDark.current
    val glass = backdrop != null && dark != null
    val connected = source.takeIf { glass }
    val motion = LocalMotionEnabled.current && (!glass || LocalGlassMotion.current.motionEnabled)
    val state = remember { MutableTransitionState(false) }
    var popupReady by remember(connected) { mutableStateOf(false) }
    state.targetState = expanded && (connected == null || popupReady)
    val transition = rememberTransition(state, label = "overflow_menu")
    val progress = transition.animateFloat(transitionSpec = {
        when {
            !motion -> snap()
            targetState && connected != null -> spring(.86f, 460f)
            targetState -> spring(.9f, 700f)
            else -> spring(1f, 1000f)
        }
    }, label = "overflow_menu_progress") { if (it) 1f else 0f }
    val latestDismiss by rememberUpdatedState(onDismissRequest)
    val latestClosed by rememberUpdatedState(onClosed)
    var closePending by remember { mutableStateOf(false) }
    SideEffect { if (expanded) closePending = true }
    val returning = connected?.popupCommitted == true
    LaunchedEffect(expanded, state.isIdle, state.currentState, closePending, returning) {
        if (closePending && !expanded && state.isIdle && !state.currentState && !returning) {
            closePending = false
            latestClosed()
        }
    }
    if (!expanded && !state.currentState && !state.targetState && state.isIdle && !returning) return
    hostWindow?.sampleContents()

    val margin = 8.dp
    val gutter = if (glass) GlassPopupGutter else 0.dp
    val density = LocalDensity.current
    val marginPixels = with(density) { margin.roundToPx() }
    val gutterPixels = with(density) { gutter.roundToPx() }
    val origin = remember { mutableStateOf(TransformOrigin.Center) }
    val position = remember(marginPixels, connected, gutterPixels) {
        OverflowMenuPositionProvider(marginPixels, connected, gutterPixels) { origin.value = it }
    }
    val scroll = rememberScrollState()
    val seed = with(density) { connected?.seedSize(48.dp.toPx()) ?: Size.Zero }
    val soften = remember(density.density) {
        with(density) { List(5) { i ->
            if (i == 0) null else BlurEffect((i * .65f).dp.toPx(), (i * .65f).dp.toPx(), TileMode.Decal)
        } }
    }
    DisposableEffect(connected, progress) {
        connected?.bind(progress)
        onDispose {
            popupReady = false
            connected?.let { if (it.progress === progress) it.bind(null) }
        }
    }

    // Start and finish on the measured button. The popup always owns a stable focusable
    // window; its moving aperture is only a visual transform of that window's contents.
    val growth = remember(connected, progress) { { connected?.menuGrowth(progress.value) ?: 1f } }
    val bounds = remember(connected, seed, origin, growth) {
        { size: Size ->
            val amount = growth()
            val width = seed.width.coerceAtMost(size.width)
            val height = seed.height.coerceAtMost(size.height)
            val left = (origin.value.pivotFractionX * size.width - width * .5f) * (1f - amount)
            val top = (origin.value.pivotFractionY * size.height - height * .5f) * (1f - amount)
            Rect(left, top, left + width + (size.width - width) * amount,
                top + height + (size.height - height) * amount)
        }
    }
    val aperture: Density.(Size, LayoutDirection) -> Rect = remember(bounds) { { size, _ -> bounds(size) } }
    val menuShape = remember(growth) {
        RoundedCornerShape(object : CornerSize {
            override fun toPx(shapeSize: Size, density: Density): Float {
                val end = with(density) { 24.dp.toPx() }
                return end + (shapeSize.minDimension * .5f - end) * (1f - growth())
            }
        })
    }
    val itemsVisible by remember(connected, progress) { derivedStateOf { connected == null || growth() > .08f } }
    val moving by remember(connected, progress) { derivedStateOf { connected != null && growth() < .999f } }
    Popup(popupPositionProvider = position, onDismissRequest = { if (expanded) latestDismiss() },
        // The position provider keeps the interactive panel inside the window. Let its
        // transparent shadow gutter extend above the status inset when the trigger touches it.
        properties = PopupProperties(focusable = true, clippingEnabled = connected == null)) {
        val popupView = LocalView.current
        var readyRequested by remember { mutableStateOf(false) }
        val firstFrame = if (connected == null || popupReady) Modifier else Modifier.drawWithContent {
            drawContent()
            if (!readyRequested) {
                readyRequested = true
                popupView.viewTreeObserver.registerFrameCommitCallback {
                    popupView.post { if (popupView.isAttachedToWindow) popupReady = true }
                }
                popupView.postInvalidateOnAnimation()
            }
        }
        // Give the shadow space outside the moving contour. The transparent gutter is
        // still inside Android's popup window, so it handles outside taps explicitly.
        val hitArea = if (!glass) Modifier else Modifier.pointerInput(connected, bounds, gutterPixels) {
            awaitEachGesture {
                val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
                val inset = gutterPixels.toFloat()
                val extent = Size((size.width - 2f * inset).coerceAtLeast(1f),
                    (size.height - 2f * inset).coerceAtLeast(1f))
                if (connected?.menuVisible(progress.value) == false || !bounds(extent).contains(down.position - Offset(inset, inset))) {
                    down.consume()
                    latestDismiss()
                }
            }
        }
        BoxWithConstraints(hitArea.motionFrameRate().then(firstFrame).padding(gutter)) {
            val frame = modifier.widthIn(max = (maxWidth - margin * 2).coerceAtLeast(1.dp))
                .heightIn(max = (maxHeight - margin * 2).coerceAtLeast(1.dp))
            val shell = if (connected == null) {
                frame.graphicsLayer {
                    scaleX = .88f + .12f * progress.value
                    scaleY = scaleX
                    alpha = (progress.value / .35f).coerceIn(0f, 1f)
                    transformOrigin = origin.value
                }
            } else connected.drawPopup(frame, popupView)
            val appearance = if (backdrop != null && dark != null)
                rememberGlassAppearance(backdrop, dark, allowPolarityChange = false) else null
            val material = if (backdrop != null && dark != null && appearance != null) {
                Modifier.liquidGlassSurface(backdrop, menuShape, dark, material = GlassMaterial.Menu,
                    appearance = appearance, observeTouch = false, aperture = if (moving) aperture else null,
                    shadowProfile = GlassShadowProfile.Popup,
                    reveal = { if (connected != null) .55f + .45f * growth() else 1f })
            } else Modifier
            Surface(modifier = shell.then(material), shape = if (glass) menuShape else MenuDefaults.shape,
                color = if (glass) Color.Transparent else MenuDefaults.containerColor,
                tonalElevation = if (glass) 0.dp else MenuDefaults.TonalElevation,
                shadowElevation = if (glass) 0.dp else MenuDefaults.ShadowElevation) {
                val actions: @Composable () -> Unit = {
                    // In the iOS footage the central rows become visible through the
                    // growing opening before the outer rows. Keep their type full size.
                    val ink = if (moving) Modifier.drawWithCache {
                        val rect = bounds(size)
                        val radius = 24.dp.toPx() + (rect.size.minDimension * .5f - 24.dp.toPx()) * (1f - growth())
                        val path = Path().apply { addRoundRect(RoundRect(rect, CornerRadius(radius))) }
                        onDrawWithContent { clipPath(path) { this@onDrawWithContent.drawContent() } }
                    }.graphicsLayer {
                        val center = bounds(size).center
                        scaleX = 1f + .32f * (1f - growth())
                        scaleY = scaleX
                        translationX = center.x - size.width * .5f
                        translationY = center.y - size.height * .5f
                        alpha = ((growth() - .08f) / .54f).coerceIn(0f, 1f)
                        renderEffect = soften[((1f - growth()) * 4f).roundToInt().coerceIn(0, 4)]
                    } else Modifier
                    Column(ink.then(if (itemsVisible) Modifier else Modifier.clearAndSetSemantics {})
                        .padding(vertical = 8.dp).width(IntrinsicSize.Max).verticalScroll(scroll)) {
                        content(glass && expanded && !moving && !scroll.canScrollBackward && !scroll.canScrollForward)
                    }
                }
                if (appearance != null && dark != null) GlassContentColors(appearance, dark) { actions() }
                else actions()
            }
        }
    }
}

internal data class OverflowOption<T>(val value: T, val label: String, val glyph: String, val tag: String, val enabled: Boolean = true)

@Composable
internal fun <T> OverflowMenuOptions(options: List<OverflowOption<T>>, canScrub: Boolean, onSelect: (T) -> Unit) {
    val bounds = remember { GlassChoiceBounds() }
    var hover by remember(options) { mutableIntStateOf(-1) }
    val gesture = if (canScrub) bounds.group(Modifier).scrubGlassChoices(options, {
        bounds.rects(options.size).mapIndexed { i, rect -> if (options[i].enabled) rect else Rect.Zero }
    }, Orientation.Vertical, onDrag = { _, _, index -> hover = index }, onEnd = { hover = -1 },
        onCommit = { onSelect(options[it].value) }) else Modifier
    Column(gesture) {
        options.forEachIndexed { index, option ->
            val frame = Modifier.testTag(option.tag)
            DropdownMenuItem(text = { VisualCenterText(option.label, Modifier.centerVisualText()) },
                leadingIcon = { AppGlyph(option.glyph) }, enabled = option.enabled,
                onClick = hapticClick { onSelect(option.value) },
                modifier = (if (canScrub) bounds.item(frame, index) else frame)
                    .then(if (hover == index) Modifier.background(MaterialTheme.colorScheme.onSurface.copy(alpha = .09f),
                        RoundedCornerShape(12.dp)) else Modifier))
        }
    }
}

/** Prefer the anchor's lower trailing corner, then the space above, and stay inside the window. */
internal class OverflowMenuPositionProvider(
    private val margin: Int,
    private val source: GlassMenuSource? = null,
    private val gutter: Int = 0,
    private val onOrigin: (TransformOrigin) -> Unit = {},
) : PopupPositionProvider {
    override fun calculatePosition(
        anchorBounds: IntRect,
        windowSize: IntSize,
        layoutDirection: LayoutDirection,
        popupContentSize: IntSize,
    ): IntOffset {
        fun fit(value: Int, size: Int, window: Int): Int {
            val edge = maxOf(margin, gutter).coerceIn(0, ((window - size) / 2).coerceAtLeast(0))
            return value.coerceIn(edge, (window - size - edge).coerceAtLeast(edge))
        }
        // A connected menu replaces its toolbar group. Keep their outer edges together.
        val group = source?.groupBounds(anchorBounds)
        val leading = group ?: anchorBounds
        val width = (popupContentSize.width - 2 * gutter).coerceAtLeast(1)
        val height = (popupContentSize.height - 2 * gutter).coerceAtLeast(1)
        val desiredX = if (layoutDirection == LayoutDirection.Ltr) leading.right - width else leading.left
        val below = group?.top ?: anchorBounds.bottom
        val above = (group?.bottom ?: anchorBounds.top) - height
        val desiredY = when {
            below + height <= windowSize.height - margin -> below
            above >= margin -> above
            windowSize.height - below >= anchorBounds.top -> below
            else -> above
        }
        val x = fit(desiredX, width, windowSize.width)
        val y = fit(desiredY, height, windowSize.height)
        // The trigger can sit just outside the popup. Keep its actual center as the pivot so
        // both edges move toward that control instead of shrinking around a detached menu edge.
        val pivotX = (anchorBounds.center.x - x).toFloat() / width
        val pivotY = (anchorBounds.center.y - y).toFloat() / height
        onOrigin(TransformOrigin(pivotX, pivotY))
        return IntOffset(x - gutter, y - gutter)
    }
}
