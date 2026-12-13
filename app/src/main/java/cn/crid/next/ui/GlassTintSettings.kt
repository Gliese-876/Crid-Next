package cn.crid.next.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderState
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.unit.dp
import cn.crid.next.core.Settings
import kotlin.math.roundToInt

private val LocalTintPreview = staticCompositionLocalOf<MutableState<Int?>?> { null }

@Composable
internal fun ProvideGlassTint(settings: Settings, content: @Composable () -> Unit) {
    val tinted = settings.liquidGlassEnabled && settings.liquidGlassTinted
    val preview = remember(tinted) { mutableStateOf<Int?>(null) }
    val percent = preview.value ?: settings.liquidGlassTintPercent
    CompositionLocalProvider(
        LocalTintPreview provides preview,
        LocalGlassTintAmount provides if (tinted) percent.coerceIn(1, 100) / 100f else 0f,
        content = content,
    )
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun GlassTintSlider(saved: Int, text: UiText, onSave: (Int) -> Unit) {
    val preview = LocalTintPreview.current ?: remember { mutableStateOf<Int?>(null) }
    DisposableEffect(preview) { onDispose { preview.value = null } }
    val slider = remember(saved) { SliderState(saved.coerceIn(1, 100).toFloat(), 0, 1f..100f) }
    val percent = slider.value.roundToInt()
    val label = text.t("色调浓度", "Tint intensity", "色調濃度")
    Column(Modifier.widthIn(max = 460.dp).fillMaxWidth()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(label, Modifier.weight(1f), style = MaterialTheme.typography.bodyMedium)
            Text("$percent%", style = MaterialTheme.typography.labelLarge, color = MaterialTheme.colorScheme.primary)
        }
        Slider(
            state = slider,
            modifier = Modifier.fillMaxWidth().testTag("glass_tint_intensity").semantics {
                contentDescription = label
                stateDescription = "$percent%"
            },
            onValueChange = {
                slider.value = it
                preview.value = it.roundToInt()
            },
            onValueChangeFinished = {
                // Preview each frame, but write the timetable only once when the gesture ends.
                val final = preview.value
                if (final != null && final != saved) onSave(final)
                preview.value = null
            },
            thumb = {
                Box(Modifier.size(34.dp, 24.dp).shadow(3.dp, CircleShape).background(Color.White, CircleShape))
            },
            track = {
                Box(Modifier.fillMaxWidth().height(6.dp).clip(CircleShape)
                    .background(MaterialTheme.colorScheme.onSurface.copy(alpha = .15f))) {
                    Box(Modifier.fillMaxHeight().fillMaxWidth((percent - 1) / 99f)
                        .background(MaterialTheme.colorScheme.primary))
                }
            },
        )
    }
}
