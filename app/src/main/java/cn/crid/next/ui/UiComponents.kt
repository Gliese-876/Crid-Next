package cn.crid.next.ui

import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.runtime.remember
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.*
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.Alignment
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp

/** Small cells use smaller corners so seven columns remain easy to scan. */
internal object CridDimensions {
    val pageInset = 16.dp
    val sectionGap = 16.dp
    val courseCorner = 12.dp
    val compactCorner = 8.dp
    val dialogCorner = 28.dp
}

@Composable internal fun SectionTitle(title: String, subtitle: String = "", action: (@Composable () -> Unit)? = null) {
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        Column(alignByVisualCenter(Modifier.weight(1f))) {
            VisualCenterText(title, Modifier.semantics { heading() }, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.SemiBold)
            if (subtitle.isNotBlank()) VisualCenterText(subtitle, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant, modifier = Modifier.padding(top = 6.dp))
        }
        if (action != null) Box(alignByVisualCenter()) { action() }
    }
}

/** Shared container hierarchy across the application. */
internal enum class AppSurfaceRole {
    Reading, Supporting, Raised, Focused, Selected,
}

internal fun ColorScheme.appSurface(role: AppSurfaceRole): Color = when (role) {
    AppSurfaceRole.Reading -> surface
    AppSurfaceRole.Supporting -> surfaceContainerLow
    AppSurfaceRole.Raised -> surfaceContainer
    AppSurfaceRole.Focused -> surfaceContainerHigh
    AppSurfaceRole.Selected -> primaryContainer
}

internal fun ColorScheme.appOnSurface(role: AppSurfaceRole): Color = when (role) {
    AppSurfaceRole.Selected -> onPrimaryContainer
    else -> onSurface
}

@Composable
internal fun appCardShape(featured: Boolean = false) =
    if (featured) MaterialTheme.shapes.extraLarge else MaterialTheme.shapes.large

@Composable
internal fun AppPrimaryButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    content: @Composable RowScope.() -> Unit,
) {
    Button(onClick = hapticClick(onClick), shapes = ButtonDefaults.shapes(),
        modifier = modifier.heightIn(min = 48.dp), enabled = enabled, content = content)
}

@Composable
internal fun PrimaryToolbarAction(glyph: String, onClick: () -> Unit, modifier: Modifier) {
    FilledIconButton(onClick = hapticClick(onClick), shapes = IconButtonDefaults.shapes(), modifier = modifier) {
        AppGlyph(glyph, LocalContentColor.current)
    }
}

@Composable
internal fun PageToolbarButton(
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    content: @Composable () -> Unit,
) {
    IconButton(onClick = hapticClick(onClick), modifier = modifier, enabled = enabled,
        shapes = IconButtonDefaults.shapes(), content = content)
}

@Composable
internal fun PageChrome(modifier: Modifier, header: @Composable () -> Unit, content: @Composable () -> Unit) {
    Column(modifier) {
        header()
        Box(Modifier.weight(1f)) { content() }
    }
}

internal data class Choice<T>(val value: T, val label: String, val glyph: String? = null, val tag: String? = null)

/** Connected choices wrap at the measured label width instead of shrinking text at large font scales. */
@Composable
internal fun <T> ChoiceGroup(choices: List<Choice<T>>, selected: T, onSelect: (T) -> Unit, enabled: Boolean = true) {
    if (choices.isEmpty()) return
    val style = MaterialTheme.typography.labelLarge
    val measurer = rememberTextMeasurer()
    val density = LocalDensity.current
    val cellWidth = remember(choices, style, measurer, density) {
        choices.maxOf { option ->
            val textWidth = measurer.measure(option.label, style, softWrap = false).size.width
            with(density) { textWidth.toDp() } + if (option.glyph != null) 48.dp else 24.dp
        }.coerceAtLeast(48.dp)
    }
    BoxWithConstraints(Modifier.fillMaxWidth()) {
        val connected = cellWidth * choices.size + 2.dp * (choices.size - 1) <= maxWidth
        FlowRow(Modifier.fillMaxWidth().selectableGroup(),
            horizontalArrangement = Arrangement.spacedBy(if (connected) 2.dp else 8.dp),
            verticalArrangement = Arrangement.spacedBy(4.dp)) {
            choices.forEachIndexed { index, option ->
                val active = selected == option.value
                val colors = MaterialTheme.colorScheme
                val shape = when {
                    !connected -> MaterialTheme.shapes.large
                    index == 0 -> ButtonGroupDefaults.connectedLeadingButtonShape
                    index == choices.lastIndex -> ButtonGroupDefaults.connectedTrailingButtonShape
                    else -> MaterialTheme.shapes.extraSmall
                }
                val frame = if (connected) Modifier.weight(1f) else Modifier
                val click = hapticClick { if (!active) onSelect(option.value) }
                Surface(selected = active, onClick = click, enabled = enabled,
                    shape = if (active) CircleShape else shape,
                    color = if (active) colors.primary else colors.surfaceContainerHighest,
                    contentColor = if (active) colors.onPrimary else colors.onSurface,
                    modifier = (option.tag?.let { frame.testTag(it) } ?: frame).heightIn(min = 48.dp)) {
                    Row(Modifier.padding(horizontal = 10.dp, vertical = 8.dp), verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp, Alignment.CenterHorizontally)) {
                        option.glyph?.let { AppGlyph(it, LocalContentColor.current, Modifier.size(18.dp)) }
                        VisualCenterText(option.label, Modifier.centerVisualText(), style = style, textAlign = TextAlign.Center)
                    }
                }
            }
        }
    }
}

@Composable internal fun SoftCard(
    modifier: Modifier = Modifier,
    role: AppSurfaceRole = AppSurfaceRole.Supporting,
    content: @Composable ColumnScope.() -> Unit,
) {
    Surface(modifier, shape = appCardShape(featured = role == AppSurfaceRole.Raised), color = MaterialTheme.colorScheme.appSurface(role),
        contentColor = MaterialTheme.colorScheme.appOnSurface(role)) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.spacedBy(12.dp), content = content)
    }
}

@Composable internal fun EmptyPanel(
    title: String,
    body: String,
    actionLabel: String,
    onAction: () -> Unit,
    illustration: IllustrationScene = IllustrationScene.REST,
    actionModifier: Modifier = Modifier,
) {
    Box(Modifier.fillMaxWidth(), contentAlignment = Alignment.Center) {
        Column(Modifier.widthIn(max = 480.dp).fillMaxWidth().padding(horizontal = 16.dp, vertical = 20.dp), horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.spacedBy(14.dp)) {
            AppIllustration(illustration, Modifier.widthIn(max = 360.dp).fillMaxWidth().height(152.dp))
            Text(title, modifier = Modifier.fillMaxWidth().semantics { heading() }, textAlign = TextAlign.Center,
                style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.SemiBold)
            Text(body, modifier = Modifier.fillMaxWidth(), textAlign = TextAlign.Center, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
            if (actionLabel.isNotEmpty()) AppPrimaryButton(onClick = onAction, modifier = actionModifier) {
                VisualCenterText(actionLabel, modifier = Modifier.centerVisualText(), textAlign = TextAlign.Center)
            }
        }
    }
}
