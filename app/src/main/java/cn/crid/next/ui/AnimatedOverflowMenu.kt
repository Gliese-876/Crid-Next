package cn.crid.next.ui

import androidx.compose.animation.core.MutableTransitionState
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.rememberTransition
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.MenuDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Surface
import androidx.compose.runtime.*
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties

@Composable
internal fun AnimatedOverflowMenu(
    expanded: Boolean,
    onDismissRequest: () -> Unit,
    onClosed: () -> Unit,
    modifier: Modifier = Modifier,
    content: @Composable ColumnScope.() -> Unit,
) {
    val motion = LocalMotionEnabled.current
    val state = remember { MutableTransitionState(false) }
    state.targetState = expanded
    val transition = rememberTransition(state, label = "overflow_menu")
    val progress = transition.animateFloat(transitionSpec = {
        when {
            !motion -> snap()
            targetState -> spring(.9f, 700f)
            else -> spring(1f, 1000f)
        }
    }, label = "overflow_menu_progress") { if (it) 1f else 0f }
    val latestDismiss by rememberUpdatedState(onDismissRequest)
    val latestClosed by rememberUpdatedState(onClosed)
    var closePending by remember { mutableStateOf(false) }
    SideEffect { if (expanded) closePending = true }
    LaunchedEffect(expanded, state.isIdle, state.currentState, closePending) {
        if (closePending && !expanded && state.isIdle && !state.currentState) {
            closePending = false
            latestClosed()
        }
    }
    if (!expanded && !state.currentState && !state.targetState && state.isIdle) return
    val margin = 8.dp
    val marginPixels = with(LocalDensity.current) { margin.roundToPx() }
    val origin = remember { mutableStateOf(TransformOrigin.Center) }
    val position = remember(marginPixels) {
        OverflowMenuPositionProvider(marginPixels, anchorGap = marginPixels / 2) { origin.value = it }
    }
    Popup(popupPositionProvider = position, onDismissRequest = { if (expanded) latestDismiss() },
        properties = PopupProperties(focusable = true)) {
        BoxWithConstraints(Modifier.motionFrameRate()) {
            val frame = modifier.widthIn(max = (maxWidth - margin * 2).coerceAtLeast(1.dp))
                .heightIn(max = (maxHeight - margin * 2).coerceAtLeast(1.dp))
                .graphicsLayer {
                    scaleX = .88f + .12f * progress.value
                    scaleY = scaleX
                    alpha = (progress.value / .35f).coerceIn(0f, 1f)
                    transformOrigin = origin.value
                }
            Surface(modifier = frame, shape = MaterialTheme.shapes.large, color = MenuDefaults.containerColor,
                tonalElevation = MenuDefaults.TonalElevation, shadowElevation = MenuDefaults.ShadowElevation) {
                Column(Modifier.padding(4.dp).widthIn(min = 152.dp).width(IntrinsicSize.Max).verticalScroll(rememberScrollState()),
                    content = content)
            }
        }
    }
}

internal data class OverflowOption<T>(val value: T, val label: String, val glyph: String, val tag: String, val enabled: Boolean = true)

@Composable
internal fun <T> OverflowMenuOptions(options: List<OverflowOption<T>>, onSelect: (T) -> Unit) {
    options.forEach { option ->
        DropdownMenuItem(text = { VisualCenterText(option.label, Modifier.centerVisualText()) },
            leadingIcon = { AppGlyph(option.glyph) }, enabled = option.enabled,
            onClick = hapticClick { onSelect(option.value) },
            modifier = Modifier.clip(MaterialTheme.shapes.medium).testTag(option.tag))
    }
}

/** Prefer the anchor's lower trailing corner, then the space above, and stay inside the window. */
internal class OverflowMenuPositionProvider(
    private val margin: Int,
    private val anchorGap: Int = 0,
    private val onOrigin: (TransformOrigin) -> Unit = {},
) : PopupPositionProvider {
    override fun calculatePosition(
        anchorBounds: IntRect,
        windowSize: IntSize,
        layoutDirection: LayoutDirection,
        popupContentSize: IntSize,
    ): IntOffset {
        fun fit(value: Int, size: Int, window: Int): Int {
            val edge = margin.coerceIn(0, ((window - size) / 2).coerceAtLeast(0))
            return value.coerceIn(edge, (window - size - edge).coerceAtLeast(edge))
        }
        val width = popupContentSize.width.coerceAtLeast(1)
        val height = popupContentSize.height.coerceAtLeast(1)
        val desiredX = if (layoutDirection == LayoutDirection.Ltr) anchorBounds.right - width else anchorBounds.left
        val below = anchorBounds.bottom + anchorGap
        val above = anchorBounds.top - height - anchorGap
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
        return IntOffset(x, y)
    }
}
