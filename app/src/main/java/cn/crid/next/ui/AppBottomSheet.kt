package cn.crid.next.ui

import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawing
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.BottomSheetDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.SheetState
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.clipPath
import androidx.compose.ui.layout.layout
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import kotlin.math.roundToInt

/** Keeps the sheet's measured height independent of its animated vertical offset. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun AppBottomSheet(
    onDismissRequest: () -> Unit,
    sheetState: SheetState = rememberModalBottomSheetState(),
    content: @Composable ColumnScope.() -> Unit,
) {
    // M3 derives the expanded anchor from measured height, and subtracts the current
    // sheet offset from content's top inset. Near full height this creates a feedback
    // loop after a fast fling. Reserve the top boundary outside that measurement;
    // the native sheet keeps its drag, nested scrolling, scrim and motion behavior.
    val topInsets = WindowInsets.safeDrawing.only(WindowInsetsSides.Top)
    val contentInsets = WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal + WindowInsetsSides.Bottom)
    val base = Modifier.motionFrameRate().windowInsetsPadding(topInsets)
    val window = rememberModalGlassWindow(opaque = false)
    val page = window?.underlay
    val dark = LocalLiquidGlassDark.current
    if (page == null || dark == null) {
        ModalBottomSheet(
            onDismissRequest = onDismissRequest, modifier = base, sheetState = sheetState,
            contentWindowInsets = { contentInsets }, content = content,
        )
        return
    }
    val radius = 32.dp
    val scrim = BottomSheetDefaults.ScrimColor
    SideEffect { window?.dim = scrim }
    val shape = RoundedCornerShape(radius)
    val margin = 8.dp
    val viewport = remember { mutableIntStateOf(0) }
    val aperture: Density.(Size, LayoutDirection) -> Rect = remember(sheetState) { { size, _ ->
        val height = viewport.intValue
        val top = if (sheetState.hasExpandedState) sheetState.requireOffset().roundToInt() else height
        Rect(0f, 0f, size.width, (height - top).toFloat().coerceIn(0f, size.height))
    } }
    val colors = LocalGlassWindowColors.current ?: MaterialTheme.colorScheme
    val fill = colors.surface
    val glassVisible by remember(sheetState) { derivedStateOf {
        !sheetState.hasExpandedState || sheetState.requireOffset() > viewport.intValue * .07f
    } }
    val material = if (glassVisible) {
        window.sampleUnderlay()
        val appearance = rememberGlassAppearance(page, dark, allowPolarityChange = false)
        Modifier.liquidGlassSurface(page, shape, dark, material = GlassMaterial.Menu, observeTouch = false,
            appearance = appearance, aperture = aperture)
    } else Modifier

    // M3 places the draggable sheet inside the caller's modifier. Move the material
    // with the anchor, then cancel that extra offset for M3's own drag and hit testing.
    val surface = base.padding(start = margin, end = margin, bottom = margin)
        .layout { measurable, constraints ->
            // These are the same dialog constraints M3 uses to calculate its anchors,
            // after safe insets and the sheet margin, including in multi-window mode.
            viewport.intValue = constraints.maxHeight
            val child = measurable.measure(constraints)
            layout(child.width, child.height) { child.placeWithLayer(0, sheetState.requireOffset().roundToInt()) }
        }
        .asWindowSource(window)
        .then(material)
        .drawWithCache {
            val bounds = aperture(size, layoutDirection)
            val corner = CornerRadius(minOf(radius.toPx(), bounds.size.minDimension / 2f))
            val outline = Path().apply { addRoundRect(RoundRect(bounds, corner)) }
            // Clip only foreground content; the corresponding shadow extends beyond the edge.
            onDrawWithContent { clipPath(outline) { this@onDrawWithContent.drawContent() } }
        }
        .drawWithContent {
            val top = sheetState.requireOffset() / viewport.intValue.coerceAtLeast(1)
            val opacity = ((.40f - top) / .33f).coerceIn(0f, 1f)
            if (opacity > 0f) drawRect(fill, alpha = opacity * opacity * (3f - 2f * opacity))
            drawContent()
        }
        .offset { IntOffset(0, -sheetState.requireOffset().roundToInt()) }
    ModalBottomSheet(
        modifier = surface,
        onDismissRequest = onDismissRequest,
        sheetState = sheetState,
        shape = shape,
        containerColor = Color.Transparent,
        contentColor = colors.onSurface,
        contentWindowInsets = { contentInsets },
        scrimColor = scrim,
        content = {
            val sheet = this
            ModalGlassEnvironment(window) { sheet.content() }
        },
    )
}
