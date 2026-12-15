package cn.crid.next.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalHapticFeedback

internal val LocalButtonHapticsEnabled = staticCompositionLocalOf { false }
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
internal fun rememberSelectionTick(): () -> Unit {
    val enabled = LocalButtonHapticsEnabled.current
    val stillEnabled by rememberUpdatedState(enabled)
    val feedback = LocalHapticFeedback.current
    return remember(enabled, feedback) {
        { if (enabled && stillEnabled) feedback.performHapticFeedback(HapticFeedbackType.SegmentTick) }
    }
}
