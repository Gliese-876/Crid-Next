package cn.crid.next.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.kyant.backdrop.backdrops.rememberCombinedBackdrop
import kotlinx.coroutines.flow.first
import kotlin.math.abs
import kotlin.math.roundToInt

internal data class GlassSegment<T>(val value: T, val label: String, val glyph: String? = null, val tag: String? = null)
private class SegmentLanding(val index: Int, val tickOnArrival: (() -> Unit)?)

@Composable
internal fun <T> GlassSegmentedControl(
    choices: List<GlassSegment<T>>, selected: T, onSelect: (T) -> Unit, host: AppSurfaceRole,
    enabled: Boolean = true,
) {
    val dark = LocalLiquidGlassDark.current
    val index = choices.indexOfFirst { it.value == selected }
    if (dark == null || index < 0) {
        WrappedSegments(choices, selected, onSelect, enabled)
        return
    }
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    val style = MaterialTheme.typography.labelLarge.copy(fontWeight = FontWeight.SemiBold)
    val measured = remember(choices, style, measurer, density) {
        choices.map { option -> measurer.measure(option.label, style, softWrap = false, maxLines = 1).size }
    }
    val minimums = remember(choices, measured, density) {
        with(density) {
            choices.indices.map { i ->
                (measured[i].width.toDp() + 16.dp + if (choices[i].glyph == null) 0.dp else 24.dp).coerceAtLeast(48.dp)
            }
        }
    }
    val trackHeight = with(density) { (measured.maxOf { it.height }.toDp() + 10.dp).coerceAtLeast(34.dp) }
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val total = minimums.fold(0.dp, Dp::plus)
        if (total > maxWidth) {
            WrappedSegments(choices, selected, onSelect, enabled)
        } else {
            val cells = remember(minimums, maxWidth) {
                val widest = minimums.max()
                if (widest * choices.size <= maxWidth) {
                    List(choices.size) { minOf(maxWidth / choices.size, maxOf(76.dp, widest)) }
                } else {
                    val extra = (maxWidth - total) / choices.size
                    minimums.map { it + extra }
                }
            }
            SegmentTrack(choices, index, onSelect, dark, MaterialTheme.colorScheme.appSurface(host), cells, trackHeight, enabled)
        }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun <T> WrappedSegments(choices: List<GlassSegment<T>>, selected: T, onSelect: (T) -> Unit, enabled: Boolean) {
    val bounds = remember { GlassChoiceBounds() }
    val glass = LocalLiquidGlassDark.current != null
    var hover by remember(choices) { mutableIntStateOf(-1) }
    val gesture = if (glass && enabled) bounds.group(Modifier).scrubGlassChoices(choices, { bounds.rects(choices.size) },
        onDrag = { _, _, index -> hover = index }, onEnd = { hover = -1 },
        onCommit = { onSelect(choices[it].value) }) else Modifier
    FlowRow(Modifier.fillMaxWidth().selectableGroup().then(gesture), horizontalArrangement = Arrangement.spacedBy(8.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp)) {
        choices.forEachIndexed { index, option ->
            val frame = option.tag?.let { Modifier.testTag(it) } ?: Modifier
            SettingsChoiceChip(option.label, option.value == selected, { onSelect(option.value) }, enabled = enabled,
                modifier = (if (glass) bounds.item(frame, index) else frame)
                    .then(if (hover == index) Modifier.border(1.dp, MaterialTheme.colorScheme.primary, CircleShape) else Modifier),
                icon = option.glyph?.let { name -> { AppGlyph(name, tint = LocalContentColor.current, modifier = Modifier.size(20.dp)) } })
        }
    }
}

private fun List<Dp>.interpolate(position: Float): Dp {
    val p = position.coerceIn(0f, lastIndex.toFloat())
    val i = p.toInt()
    return this[i] + (this[minOf(i + 1, lastIndex)] - this[i]) * (p - i)
}

@Composable
private fun <T> SegmentTrack(
    choices: List<GlassSegment<T>>, selected: Int, onSelect: (T) -> Unit, dark: Boolean,
    host: Color, cells: List<Dp>, height: Dp, enabled: Boolean,
) {
    val scheme = MaterialTheme.colorScheme
    val motion = LocalGlassMotion.current.motionEnabled
    val contrast = LocalGlassContrast.current >= .5f
    val touch = rememberGlassTouch()
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    var touching by remember { mutableStateOf(false) }
    var scrubbing by remember { mutableStateOf(false) }
    var preview by remember { mutableFloatStateOf(Float.NaN) }
    var landing by remember { mutableStateOf<SegmentLanding?>(null) }
    val lift = animateFloatAsState(if (touching && motion && !contrast) 1f else 0f,
        if (motion && !contrast) spring(.78f, 560f) else snap(), label = "segment lift")
    val raised by remember { derivedStateOf { lift.value > .012f } }
    val target = if (preview.isFinite()) preview else (landing?.index ?: selected).toFloat()
    val position = animateFloatAsState(target,
        if (scrubbing || !motion) snap() else spring(.78f, 560f), label = "segment position")
    val tick = rememberGlassSelectionTick()
    LaunchedEffect(landing) {
        val destination = landing ?: return@LaunchedEffect
        destination.tickOnArrival?.let { emit ->
            // A keyboard activation or a quick tap can leave the lens several slots away.
            // The detent is the physical boundary where this slot becomes the nearest one.
            snapshotFlow { abs(position.value - destination.index) < .5f }.first { it }
            if (landing === destination) emit()
        }
        // Keep the local target through release, including while the preference is saving.
        snapshotFlow { position.value == destination.index.toFloat() }.first { it }
        if (landing === destination) landing = null
    }
    fun select(index: Int, feedbackOnArrival: Boolean) {
        val changed = index != (landing?.index ?: selected)
        val immediate = !motion || abs(position.value - index) < .5f
        if (changed) landing = SegmentLanding(index, tick.takeIf { feedbackOnArrival && !immediate })
        onSelect(choices[index].value)
        if (changed && immediate && feedbackOnArrival) tick()
    }
    val count = choices.size
    val edges = remember(cells) { cells.runningFold(0.dp, Dp::plus) }
    val bounds = remember { GlassChoiceBounds() }
    val gesture = if (!enabled) Modifier else bounds.group(Modifier).scrubGlassChoices(choices to rtl, { bounds.rects(count) },
        onPress = { index ->
            landing = null
            touching = true
            preview = index.toFloat()
        },
        onDrag = { point, size, _ ->
            scrubbing = true
            val x = if (rtl) size.width - point.x else point.x
            val along = edges.last() * (x / size.width.coerceAtLeast(1)).coerceIn(0f, 1f)
            val i = (edges.indexOfLast { it <= along }).coerceIn(0, count - 1)
            preview = (i - .5f + (along - edges[i]) / cells[i]).coerceIn(0f, (count - 1).toFloat())
        },
        onEnd = {
            touching = false
            scrubbing = false
            preview = Float.NaN
        },
        onCommit = { select(it, feedbackOnArrival = false) })

    // The cap interpolates both edges when adjacent labels need different widths.
    val cap = Modifier.offset { IntOffset((edges.interpolate(position.value.coerceAtMost(cells.lastIndex.toFloat())) + 2.dp).roundToPx(), 0) }
        .layout { measurable, _ ->
            val width = (cells.interpolate(position.value) - 4.dp).roundToPx()
            val placeable = measurable.measure(Constraints.fixed(width, (height - 4.dp).roundToPx()))
            layout(placeable.width, placeable.height) { placeable.place(0, 0) }
        }
    val trackColor = (if (dark) Color.White.copy(alpha = .10f) else Color.Black.copy(alpha = .07f)).compositeOver(host)
    val capColor = if (dark) Color.White.copy(alpha = .22f).compositeOver(trackColor) else Color.White
    // Capture exactly what lies under the travelling lens, including the original glyphs.
    // The extra vertical space holds the lifted cap without changing the hit targets.
    val scene = if (raised) rememberGlassBackdrop(crossWindow = false) else null
    val response = if (enabled && motion && !contrast) Modifier.glassTouch(touch, deform = false) else Modifier
    val trackFrame = Modifier.width(edges.last()).height(maxOf(48.dp, height * 1.37f))
        .testTag("glass_segment_track").selectableGroup().then(response).then(gesture)
    Box(trackFrame) {
        val layer = Modifier.matchParentSize()
        Box(scene?.capture(layer) ?: layer) {
            Box(Modifier.align(Alignment.Center).fillMaxWidth().height(height).background(trackColor, CircleShape))
            if (!raised) {
                val rim = if (contrast) Modifier.border(1.5.dp, scheme.onSurface, CircleShape) else Modifier
                Box(Modifier.align(Alignment.CenterStart).then(cap).shadow(1.dp, CircleShape)
                    .background(capColor, CircleShape).then(rim))
            }
            Row(Modifier.matchParentSize(), verticalAlignment = Alignment.CenterVertically) {
                choices.forEachIndexed { i, option ->
                    val activeInk = if (preview.isFinite()) i == preview.roundToInt() else i == selected
                    val ink = when {
                        !enabled -> scheme.onSurface.copy(alpha = .38f)
                        activeInk || contrast -> scheme.onSurface
                        else -> scheme.onSurfaceVariant
                    }
                    val interaction = remember { MutableInteractionSource() }
                    val focused by interaction.collectIsFocusedAsState()
                    Row(bounds.item(Modifier.width(cells[i]).fillMaxHeight(), i)
                        .then(option.tag?.let { Modifier.testTag(it) } ?: Modifier)
                        .then(if (focused) Modifier.border(2.dp, scheme.primary, CircleShape) else Modifier)
                        .selectable(selected = selected == i, enabled = enabled, interactionSource = interaction,
                            indication = null, role = Role.RadioButton, onClick = { select(i, feedbackOnArrival = true) }),
                        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally),
                        verticalAlignment = Alignment.CenterVertically) {
                        option.glyph?.let { AppGlyph(it, tint = ink, modifier = Modifier.size(18.dp)) }
                        Text(option.label, color = ink, style = MaterialTheme.typography.labelLarge,
                            fontWeight = if (activeInk) FontWeight.SemiBold else FontWeight.Medium,
                            maxLines = 1, softWrap = false)
                    }
                }
            }
        }
        if (scene != null) {
            val background = remember(host) { SolidColorBackdrop(host) }
            val combined = rememberCombinedBackdrop(background, scene)
            Box(Modifier.align(Alignment.CenterStart).then(cap).graphicsLayer {
                val amount = lift.value.coerceIn(0f, 1f)
                scaleX = 1f + .115f * amount
                scaleY = 1f + .37f * amount
            }.liquidGlassSurface(combined, CircleShape, dark, material = GlassMaterial.InteractiveSelection,
                touch = touch, observeTouch = false).testTag("glass_segment_lens"))
        }
    }
}
