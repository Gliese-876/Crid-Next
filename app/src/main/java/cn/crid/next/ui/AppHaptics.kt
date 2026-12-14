package cn.crid.next.ui

import android.view.View
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.pager.PagerState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.snapshotFlow
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.platform.LocalView
import androidx.core.view.HapticFeedbackConstantsCompat
import androidx.core.view.ViewCompat
import kotlinx.coroutines.flow.collectLatest
import kotlin.math.abs

internal val LocalButtonHapticsEnabled = staticCompositionLocalOf { false }
// Compose exposes SegmentTick but not Android's GESTURE_START in this version.
internal val LocalGlassViewHaptic = staticCompositionLocalOf<(View, Int) -> Unit> {
    { view, effect -> ViewCompat.performHapticFeedback(view, effect) }
}

/** Keep feedback on the action so disabled controls and cancelled taps stay quiet. */
@Composable
internal fun hapticClick(action: () -> Unit): () -> Unit {
    if (!LocalButtonHapticsEnabled.current) return action
    val feedback = LocalHapticFeedback.current
    return remember(feedback, action) { { feedback.performHapticFeedback(HapticFeedbackType.VirtualKey); action() } }
}

@Composable
internal fun hapticToggle(action: (Boolean) -> Unit): (Boolean) -> Unit {
    if (!LocalButtonHapticsEnabled.current) return action
    val feedback = LocalHapticFeedback.current
    return remember(feedback, action) { { checked -> feedback.performHapticFeedback(HapticFeedbackType.VirtualKey); action(checked) } }
}

/** Capture on user commit; a pending landing also respects a preference switched off in flight. */
@Composable
internal fun rememberGlassSelectionTick(): () -> Unit {
    val enabled = LocalButtonHapticsEnabled.current
    val stillEnabled by rememberUpdatedState(enabled)
    val feedback = LocalHapticFeedback.current
    return remember(enabled, feedback) {
        { if (enabled && stillEnabled) feedback.performHapticFeedback(HapticFeedbackType.SegmentTick) }
    }
}

@Composable
internal fun rememberGlassPickup(): () -> Unit {
    val enabled by rememberUpdatedState(LocalButtonHapticsEnabled.current)
    val view = LocalView.current
    val dispatch = LocalGlassViewHaptic.current
    return remember(view, dispatch) {
        { if (enabled) dispatch(view, HapticFeedbackConstantsCompat.GESTURE_START) }
    }
}

@Composable
internal fun GlassPageDragHaptics(pager: PagerState) {
    val tick by rememberUpdatedState(rememberGlassSelectionTick())
    LaunchedEffect(pager) {
        pager.interactionSource.interactions.collectLatest { interaction ->
            if (interaction is DragInteraction.Start) {
                var previous = pager.settledPage
                val fingerTick = tick
                snapshotFlow { pager.currentPage }.collect { page ->
                    repeat(abs(page - previous)) { fingerTick() }
                    previous = page
                }
            }
        }
    }
}

/** The row action and an accepted thumb drag share the same commit and release haptic. */
@Composable
internal fun glassToggle(checked: Boolean, action: (Boolean) -> Unit): (Boolean) -> Unit {
    val enabled = LocalButtonHapticsEnabled.current
    val feedback = LocalHapticFeedback.current
    return remember(checked, action, enabled, feedback) {
        { next ->
            if (next != checked) {
                action(next)
                if (enabled) feedback.performHapticFeedback(if (next) HapticFeedbackType.ToggleOn else HapticFeedbackType.ToggleOff)
            }
        }
    }
}

@Composable
internal fun glassAction(action: () -> Unit): () -> Unit {
    if (!LocalButtonHapticsEnabled.current) return action
    val feedback = LocalHapticFeedback.current
    return remember(feedback, action) {
        { action(); feedback.performHapticFeedback(HapticFeedbackType.GestureEnd) }
    }
}
