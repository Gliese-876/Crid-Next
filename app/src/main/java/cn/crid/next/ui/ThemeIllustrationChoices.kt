package cn.crid.next.ui

import androidx.annotation.DrawableRes
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.*
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import cn.crid.next.R

private enum class InterfaceTheme(val label: String, @DrawableRes val illustration: Int, val tag: String) {
    Glass("Liquid Glass", R.drawable.theme_liquid_glass, "theme_liquid_glass"),
    Material("Material Design Expressive", R.drawable.theme_material_expressive, "theme_material_expressive"),
}

@Composable
internal fun ThemeIllustrationChoices(glass: Boolean, onSelect: (Boolean) -> Unit) {
    val current = if (glass) InterfaceTheme.Glass else InterfaceTheme.Material
    val choices = InterfaceTheme.entries
    val bounds = remember { GlassChoiceBounds() }
    var hover by remember { mutableIntStateOf(-1) }
    val tick = rememberGlassSelectionTick()
    fun select(theme: InterfaceTheme) {
        if (theme != current) onSelect(theme == InterfaceTheme.Glass)
    }
    BoxWithConstraints(Modifier.widthIn(max = 460.dp).fillMaxWidth()) {
        val stacked = maxWidth < 220.dp * LocalDensity.current.fontScale.coerceAtLeast(1f)
        val group = bounds.group(Modifier.fillMaxWidth().selectableGroup().testTag("interface_theme_choices"))
        val card: @Composable (Int, InterfaceTheme, Modifier) -> Unit = { i, theme, modifier ->
            ThemeIllustrationCard(theme, selected = theme == current, preview = hover == i, stacked = stacked,
                modifier = bounds.item(modifier, i), onClick = {
                    if (theme != current) tick()
                    select(theme)
                })
        }
        if (stacked) {
            Column(group, verticalArrangement = Arrangement.spacedBy(8.dp)) {
                choices.forEachIndexed { i, theme -> card(i, theme, Modifier.fillMaxWidth()) }
            }
        } else {
            Row(group.scrubGlassChoices(choices, { bounds.rects(choices.size) },
                onDrag = { _, _, index -> hover = index }, onEnd = { hover = -1 },
                onCommit = { select(choices[it]) }).height(IntrinsicSize.Min),
                horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                choices.forEachIndexed { i, theme -> card(i, theme, Modifier.weight(1f).fillMaxHeight()) }
            }
        }
    }
}

@Composable
private fun ThemeIllustrationCard(theme: InterfaceTheme, selected: Boolean, preview: Boolean, stacked: Boolean,
    modifier: Modifier, onClick: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    val shape = RoundedCornerShape(16.dp)
    var focused by remember { mutableStateOf(false) }
    val emphasized = selected || preview || focused
    val frame = modifier.testTag(theme.tag).clip(shape)
        .background(if (selected) colors.surfaceContainerHigh else colors.surface)
        .border(if (emphasized) 2.dp else 1.dp, if (emphasized) colors.primary else colors.outlineVariant, shape)
        .onFocusChanged { focused = it.isFocused }
        .selectable(selected = selected, role = Role.RadioButton, onClick = onClick)
    val art: @Composable (Modifier) -> Unit = { imageModifier ->
        Box(imageModifier) {
            Image(painterResource(theme.illustration), contentDescription = null,
                modifier = Modifier.matchParentSize(), contentScale = ContentScale.Crop)
            if (selected) {
                Box(Modifier.align(Alignment.TopEnd).padding(7.dp).size(21.dp).background(colors.primary, CircleShape),
                    contentAlignment = Alignment.Center) {
                    AppGlyph("check", colors.onPrimary, Modifier.size(14.dp))
                }
            }
        }
    }
    val label: @Composable (Modifier) -> Unit = { labelModifier ->
        Text(theme.label, modifier = labelModifier.padding(horizontal = 10.dp, vertical = 8.dp),
            color = colors.onSurface, style = MaterialTheme.typography.labelLarge,
            fontWeight = if (selected) FontWeight.SemiBold else FontWeight.Medium)
    }
    if (stacked) {
        Row(frame, verticalAlignment = Alignment.CenterVertically) {
            art(Modifier.width(84.dp).aspectRatio(1.5f))
            label(Modifier.weight(1f))
        }
    } else {
        Column(frame) {
            art(Modifier.fillMaxWidth().aspectRatio(1.5f))
            Box(Modifier.fillMaxWidth().weight(1f), contentAlignment = Alignment.CenterStart) {
                label(Modifier)
            }
        }
    }
}
