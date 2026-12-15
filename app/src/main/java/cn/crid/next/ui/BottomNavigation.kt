package cn.crid.next.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.AbsoluteAlignment
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.sp
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.toSize
import kotlinx.coroutines.flow.first
import kotlin.math.floor
import kotlin.math.roundToInt

@Composable
internal fun MaterialSideNavigation(
    destinations: List<Pair<String, String>>,
    selectedRoute: String,
    expanded: Boolean,
    modifier: Modifier,
    onNavigate: (String) -> Unit,
) {
    // A landscape window can be much shorter than the rail, especially with large text.
    Column(
        modifier.background(MaterialTheme.colorScheme.surfaceContainer)
            .testTag("side_navigation")
            .windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Vertical + WindowInsetsSides.Start))
            .selectableGroup()
            .verticalScroll(rememberScrollState())
            .padding(horizontal = if (expanded) 12.dp else 4.dp, vertical = 16.dp),
        verticalArrangement = Arrangement.spacedBy(4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        destinations.forEach { (route, label) ->
            val selected = selectedRoute == route
            WideNavigationRailItem(
                selected = selected,
                railExpanded = expanded,
                onClick = hapticClick { onNavigate(route) },
                modifier = Modifier.fillMaxWidth().testTag("nav_$route"),
                icon = { AppGlyph(route, LocalContentColor.current, filled = selected) },
                label = { Text(label, maxLines = 2, textAlign = if (expanded) TextAlign.Start else TextAlign.Center) },
            )
        }
    }
}

// Size the full row against its widest selected label. Each destination keeps
// the same baseline and point size when the user switches tabs.
@Composable
private fun navigationLabelSize(destinations: List<Pair<String, String>>): androidx.compose.ui.unit.TextUnit {
    val density = LocalDensity.current
    val width = LocalWindowInfo.current.containerSize.width / destinations.size.coerceAtLeast(1)
    val room = width - with(density) { 8.dp.roundToPx() }
    val style = MaterialTheme.typography.labelMedium
    if (with(density) { 68.sp.toPx() } <= room) return style.fontSize
    val measurer = rememberTextMeasurer(cacheSize = 4)
    return remember(measurer, room, style, destinations) {
        val bold = style.copy(fontWeight = FontWeight.Bold)
        val widest = destinations.maxOfOrNull { (_, label) ->
            measurer.measure(label, bold, softWrap = false, maxLines = 1).size.width
        } ?: 0
        if (widest <= room || widest == 0) style.fontSize
        else (floor(style.fontSize.value * room / widest * 2f) / 2f).coerceAtLeast(8f).sp
    }
}

@Composable
internal fun CridBottomNavigation(
    destinations: List<Pair<String, String>>,
    selectedRoute: String,
    pagePosition: () -> Float,
    onNavigate: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    val routes = remember(destinations) { destinations.map { it.first } }
    val labelSize = navigationLabelSize(destinations)
    val anchors = remember(routes) { mutableStateMapOf<String, Rect>() }
    var origin by remember { mutableStateOf(Offset.Zero) }
    val scheme = MaterialTheme.colorScheme
    Box(modifier.fillMaxWidth().background(scheme.surfaceContainer).testTag("bottom_navigation")
        .onGloballyPositioned { origin = it.positionInRoot() }) {
        // The single indicator follows a partially dragged page even before selection changes.
        if (routes.isNotEmpty() && routes.all { it in anchors }) {
            Box(Modifier.align(AbsoluteAlignment.TopLeft).tabIndicatorOffset(64.dp, 32.dp) {
                pagerCenter(routes, anchors, selectedRoute, pagePosition()) - origin
            }.requiredSize(64.dp, 32.dp).background(scheme.secondaryContainer, CircleShape).indicatorTag())
        }
        ShortNavigationBar(containerColor = Color.Transparent) {
            val colors = ShortNavigationBarItemDefaults.colors(selectedIndicatorColor = Color.Transparent)
            destinations.forEach { (route, label) ->
                val selected = selectedRoute == route
                ShortNavigationBarItem(
                    selected = selected,
                    onClick = hapticClick { onNavigate(route) },
                    modifier = Modifier.testTag("nav_$route"),
                    icon = {
                        Box(Modifier.testTag("nav_icon_$route").tabAnchor(anchors, route)) {
                            AppGlyph(route, LocalContentColor.current, filled = selected)
                        }
                    },
                    label = {
                        Text(
                            label, maxLines = 1, softWrap = false, textAlign = TextAlign.Center,
                            fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium,
                            fontSize = labelSize,
                        )
                    },
                    colors = colors,
                )
            }
        }
    }
}

private fun Modifier.tabAnchor(anchors: MutableMap<String, Rect>, route: String) = onGloballyPositioned {
    anchors[route] = Rect(it.positionInRoot(), it.size.toSize())
}

private fun Modifier.indicatorTag() =
    testTag("bottom_navigation_indicator").semantics { hideFromAccessibility() }

private fun Modifier.tabIndicatorOffset(width: Dp, height: Dp, center: () -> Offset) = absoluteOffset {
    val point = center()
    IntOffset((point.x - width.toPx() / 2f).roundToInt(), (point.y - height.toPx() / 2f).roundToInt())
}

private fun pagerCenter(routes: List<String>, anchors: Map<String, Rect>, selected: String, page: Float): Offset {
    val position = (if (page.isFinite()) page else routes.indexOf(selected).toFloat())
        .coerceIn(0f, routes.lastIndex.toFloat())
    val index = floor(position).toInt()
    val start = anchors.getValue(routes[index]).center
    val end = anchors.getValue(routes[(index + 1).coerceAtMost(routes.lastIndex)]).center
    return start + (end - start) * (position - index)
}
