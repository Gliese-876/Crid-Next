package cn.crid.next.ui

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.foundation.border
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.collectIsPressedAsState
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.absoluteOffset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.AbsoluteAlignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.compositeOver
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import kotlin.math.abs
import kotlin.math.roundToInt

private val trackWidth = 54.dp
private val trackHeight = 31.dp
private val thumbWidth = 29.dp
private val thumbHeight = 25.dp
private val thumbInset = (trackHeight - thumbHeight) / 2
private val thumbTravel = trackWidth - thumbWidth - thumbInset * 2

/** The containing row owns the single switch action, including keyboard and accessibility clicks. */
@Composable
internal fun GlassSwitch(
    checked: Boolean, enabled: Boolean, dark: Boolean, interaction: InteractionSource,
    onChecked: (Boolean) -> Unit, modifier: Modifier = Modifier,
) {
    val rtl = LocalLayoutDirection.current == LayoutDirection.Rtl
    val animated = LocalGlassMotion.current.motionEnabled
    val contrast = LocalGlassContrast.current >= .5f
    val touch = if (enabled && animated && !contrast) rememberGlassTouch() else null
    val rowPressed by interaction.collectIsPressedAsState()
    var touching by remember(enabled) { mutableStateOf(false) }
    var drag by remember(enabled) { mutableFloatStateOf(Float.NaN) }
    val value by rememberUpdatedState(checked)
    val commit by rememberUpdatedState(onChecked)
    val travel = animateFloatAsState(
        if (drag.isFinite()) drag else if (checked) 1f else 0f,
        if (drag.isFinite() || !animated) snap() else spring(.82f, 640f), label = "switch position",
    )
    val clear = animateFloatAsState(if (touch != null && (touching || rowPressed)) 1f else 0f,
        if (touch != null) spring(.85f, 650f) else snap(), label = "switch glass")
    val lensVisible by remember { derivedStateOf { clear.value > .008f } }
    val track = if (touch != null && lensVisible) rememberGlassBackdrop(crossWindow = false) else null
    val scheme = MaterialTheme.colorScheme
    val off = scheme.onSurface.copy(alpha = if (dark) .32f else .19f).compositeOver(scheme.surface)
    val on = if (dark) Color(0xFF30D158) else Color(0xFF34C759)
    val response = if (touch == null) Modifier else Modifier.glassTouch(touch, deform = false)
    val gesture = if (enabled) response.pointerInput(rtl) {
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
            touching = true
            var scrubbing = false
            try {
                while (true) {
                    val event = awaitPointerEvent(PointerEventPass.Initial)
                    val change = event.changes.firstOrNull { it.id == down.id } ?: break
                    if (change.isConsumed || event.changes.size != 1) break
                    val delta = change.position - down.position
                    if (!scrubbing && abs(delta.y) > viewConfiguration.touchSlop && abs(delta.y) > abs(delta.x)) break
                    if (change.pressed && abs(delta.x) > viewConfiguration.touchSlop) scrubbing = true
                    if (scrubbing) {
                        change.consume()
                        val x = if (rtl) size.width - change.position.x else change.position.x
                        drag = ((x - thumbInset.toPx() - thumbWidth.toPx() / 2) / thumbTravel.toPx()).coerceIn(0f, 1f)
                    }
                    if (!change.pressed) {
                        val next = drag >= .5f
                        val p = change.position
                        if (scrubbing && p.x in 0f..size.width.toFloat() && p.y in 0f..size.height.toFloat() && next != value) {
                            commit(next)
                        }
                        break
                    }
                }
            } finally {
                touching = false
                drag = Float.NaN
            }
        }
    } else Modifier
    val opacity = if (enabled) Modifier else Modifier.alpha(.38f)
    Box(modifier.size(trackWidth, trackHeight).testTag("glass_switch_track").then(gesture).then(opacity)) {
        val trackFrame = Modifier.matchParentSize().then(
            if (contrast) Modifier.border(1.5.dp, scheme.onSurface, CircleShape) else Modifier)
        Box((track?.capture(trackFrame) ?: trackFrame).drawBehind {
            drawRoundRect(lerp(off, on, travel.value.coerceIn(0f, 1f)), cornerRadius = CornerRadius(size.height / 2))
        })
        val surface = when {
            contrast -> Modifier.border(1.5.dp, Color.Black, CircleShape)
            track != null && touch != null -> Modifier.liquidGlassSurface(track, CircleShape, dark,
                material = GlassMaterial.Clear, touch = touch, observeTouch = false)
            else -> Modifier.shadow(2.dp, CircleShape)
        }
        val expansion = if (track != null) Modifier.graphicsLayer {
            val lift = clear.value
            scaleX = 1f + .14f * lift
            scaleY = 1f + .19f * lift
        } else Modifier
        Box(Modifier.align(AbsoluteAlignment.CenterLeft).absoluteOffset {
            val p = if (rtl) 1f - travel.value else travel.value
            IntOffset((thumbInset.toPx() + thumbTravel.toPx() * p).roundToInt(), 0)
        }.size(thumbWidth, thumbHeight).then(expansion).then(surface).drawBehind {
            drawRoundRect(Color.White, cornerRadius = CornerRadius(size.height / 2),
                alpha = if (track == null) 1f else (1f - clear.value * .97f).coerceIn(0f, 1f))
        })
    }
}
