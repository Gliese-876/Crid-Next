package cn.crid.next.ui

import androidx.compose.animation.animateColorAsState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.material3.RadioButton
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.unit.dp

/** A quiet surface tint keeps term and plan selection in the same tonal family. */
internal fun planCardContainer(scheme: ColorScheme, selected: Boolean): Color =
    if (selected) lerp(scheme.surfaceContainer, scheme.primaryContainer, .18f)
    else scheme.surfaceContainerLow

@Composable
internal fun PlanCard(
    selected: Boolean, modifier: Modifier, title: String, summary: String, dates: String? = null,
    onSelect: () -> Unit, editLabel: String, onEdit: (ModalOrigin) -> Unit,
    deleteLabel: String, onDelete: (ModalOrigin) -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    val container by animateColorAsState(planCardContainer(colors, selected), AppMotion.pageSpring(), label = "Plan selection")
    val edit = rememberModalOrigin()
    val delete = rememberModalOrigin()
    Surface(modifier, shape = appCardShape(), color = container, contentColor = colors.onSurface) {
        BoxWithConstraints(Modifier.padding(start = 16.dp, end = 8.dp, top = 12.dp, bottom = 12.dp)) {
            // Keep the date range and both 48 dp actions intact when larger text forces a second row.
            val stacked = maxWidth < 104.dp + 214.dp * LocalDensity.current.fontScale.coerceAtLeast(1f)
            val details: @Composable (Modifier) -> Unit = { frame ->
                Row(frame.heightIn(min = 56.dp).selectable(selected, role = Role.RadioButton, onClick = hapticClick(onSelect)),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    RadioButton(selected, onClick = null, modifier = alignByVisualCenter())
                    Column(alignByVisualCenter(Modifier.weight(1f)), verticalArrangement = Arrangement.spacedBy(3.dp)) {
                        VisualCenterText(title, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold)
                        if (dates != null) VisualCenterText(dates, style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant)
                        VisualCenterText(summary, style = MaterialTheme.typography.bodySmall, color = colors.onSurfaceVariant)
                    }
                }
            }
            val actions: @Composable () -> Unit = {
                Row {
                    GlyphAction("edit", editLabel, { edit.capture(); onEdit(edit) }, modifier = Modifier.modalOrigin(edit))
                    GlyphAction("delete", deleteLabel, { delete.capture(); onDelete(delete) },
                        tint = colors.error, modifier = Modifier.modalOrigin(delete))
                }
            }
            if (stacked) {
                Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.End) {
                    details(Modifier.fillMaxWidth().padding(end = 8.dp))
                    actions()
                }
            } else {
                Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
                    details(Modifier.weight(1f))
                    actions()
                }
            }
        }
    }
}
