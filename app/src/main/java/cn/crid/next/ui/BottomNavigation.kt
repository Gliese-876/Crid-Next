package cn.crid.next.ui

import androidx.compose.animation.core.animate
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.snap
import androidx.compose.animation.core.spring
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.Orientation
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.selectable
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.ui.AbsoluteAlignment
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.zIndex
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.CompositingStrategy
import androidx.compose.ui.graphics.LayerOutsets
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.util.VelocityTracker
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.layout.positionInRoot
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.toSize
import com.kyant.backdrop.Backdrop
import com.kyant.backdrop.backdrops.rememberCombinedBackdrop
import kotlinx.coroutines.Job
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import kotlin.math.abs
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

@Composable
internal fun CridBottomNavigation(
    destinations: List<Pair<String, String>>,
    selectedRoute: String,
    pagePosition: () -> Float,
    onNavigate: (String) -> Unit,
    modifier: Modifier = Modifier,
    backdrop: Backdrop? = null,
    dark: Boolean = false,
    minimized: Boolean = false,
    onExpand: () -> Unit = {},
    pagerGestures: InteractionSource? = null,
) {
    val routes = remember(destinations) { destinations.map { it.first } }
    val anchors = remember(routes, backdrop != null) { mutableStateMapOf<String, Rect>() }
    var origin by remember { mutableStateOf(Offset.Zero) }
    val scheme = MaterialTheme.colorScheme
    if (backdrop == null) {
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
                        label = { Text(label, maxLines = 2, textAlign = TextAlign.Center,
                            fontWeight = if (selected) FontWeight.Bold else FontWeight.Medium) },
                        colors = colors,
                    )
                }
            }
        }
        return
    }

    val appearance = rememberGlassAppearance(backdrop, dark)
    val ink by rememberGlassInk(appearance, dark, scheme)
    val touch = rememberGlassTouch()
    val scope = rememberCoroutineScope()
    val scrub = remember(routes) { TabSelectionMotion(scope) }
    DisposableEffect(scrub) { onDispose { scrub.clear() } }
    val motionEnabled = LocalGlassMotion.current.motionEnabled
    val navigate by rememberUpdatedState(onNavigate)
    val tick by rememberUpdatedState(rememberGlassSelectionTick())
    val pickup = rememberGlassPickup()
    var feedbackRequest by remember { mutableIntStateOf(0) }
    val onPickup = { feedbackRequest++; pickup() }
    val currentSelection by rememberUpdatedState(selectedRoute)
    val configuration = LocalConfiguration.current
    val windowWidth = configuration.screenWidthDp.dp
    // On a phone leave visible space above the system gesture/three-button area.
    // A short split-screen window needs more room for the timetable itself.
    val shortWindow = configuration.screenHeightDp in 1 until 480
    val bottomGap = if (shortWindow) 10.dp else 16.dp
    val itemHeight = if (shortWindow) 52.dp else 56.dp
    val compactDiameter = itemHeight
    // Split a single rounded pixel budget. Rounding each edge separately makes a 60 dp
    // tray two pixels taller on some displays and shifts the content as it collapses.
    val verticalSpace = with(LocalDensity.current) {
        (if (shortWindow) 60.dp else 68.dp).roundToPx() - itemHeight.roundToPx()
    }
    val topInset = with(LocalDensity.current) { (verticalSpace / 2).toDp() }
    val bottomInset = with(LocalDensity.current) { (verticalSpace - verticalSpace / 2).toDp() }
    // Give wrapped labels more room at accessibility text sizes.
    val sideInset = (windowWidth * (.06f / LocalDensity.current.fontScale.coerceAtLeast(1f))).coerceIn(8.dp, 26.dp)
    var expandedByTap by remember(minimized) { mutableStateOf(false) }
    val compact = minimized && !expandedByTap && LocalDensity.current.fontScale < 1.3f && !touchExplorationActive()
    val collapse = animateFloatAsState(if (compact) 1f else 0f,
        if (motionEnabled) spring(.94f, 500f) else snap(), label = "tab bar width")
    val fullyCompact by remember { derivedStateOf { collapse.value >= .999f } }
    val showingCompact by remember { derivedStateOf { collapse.value > .002f } }
    val lensVisible by remember { derivedStateOf { collapse.value < 1f / 3.2f } }
    val aperture: Density.(Size, LayoutDirection) -> Rect = remember(collapse, compactDiameter) {
        { size, direction ->
            val amount = collapse.value.coerceIn(0f, 1f)
            val side = compactDiameter.toPx().coerceAtMost(size.minDimension)
            val width = size.width + (side - size.width) * amount
            val height = size.height + (side - size.height) * amount
            val x = if (direction == LayoutDirection.Ltr) 0f else size.width - width
            Rect(x, size.height - height, x + width, size.height)
        }
    }
    var expandedHeight by remember(windowWidth, LocalDensity.current.fontScale, destinations) { mutableIntStateOf(0) }
    val latestPage by rememberUpdatedState(pagePosition)
    val selectTab: (String, Boolean) -> Unit = { route, physical ->
        val request = ++feedbackRequest
        val committedTick = tick
        val feedback: (() -> Unit)? = if (physical) null else {
            { if (feedbackRequest == request) committedTick() }
        }
        if (route != (scrub.destination ?: currentSelection)) {
            val start = scrub.visualPosition(latestPage()).takeIf { it.isFinite() }
                ?: routes.indexOf(currentSelection).coerceAtLeast(0).toFloat()
            scrub.settle(route, start, routes.indexOf(route), scrub.velocity, motionEnabled, feedback)
        } else feedback?.invoke()
        navigate(route)
    }
    val travelling by remember(scrub, routes, selectedRoute) {
        val selected = routes.indexOf(selectedRoute)
        derivedStateOf {
            val page = latestPage()
            val centre = scrub.visualPosition(page)
            // A completed scrub may wait here for the pager's own long-distance scroll.
            // Release the optical lift as soon as the visible lens itself reaches the tab.
            scrub.dragging || abs(centre - selected) > .015f ||
                (scrub.destination != null && abs(scrub.velocity) > .3f)
        }
    }
    val highContrast = LocalGlassContrast.current >= .5f
    val allowLift = !compact && !showingCompact && motionEnabled && !highContrast
    val travelLift = animateFloatAsState(if (allowLift && travelling) 1f else 0f,
        spring(.9f, 560f, visibilityThreshold = .002f), label = "tab_travel_lift")
    val lift = remember(touch, travelLift, allowLift) {
        { if (allowLift) maxOf(touch.pressure, travelLift.value).coerceIn(0f, 1f) else 0f }
    }
    val needsLens by remember(lift, travelling, allowLift) { derivedStateOf { (allowLift && travelling) || lift() > .003f } }
    // Resting selection is ink on the tray. Only a lifted optic needs the actual page
    // beyond the rim and a recording of the tray underneath it.
    val tray = if (needsLens && lensVisible) rememberGlassBackdrop(crossWindow = false) else null
    val underLens = if (tray != null) rememberCombinedBackdrop(backdrop, tray) else null
    // Once a moving lens carries ink, leave it on the same side of the row until its
    // entire optical pass has faded out. A second touch can interrupt that landing.
    var hasCarriedInk by remember(tray) { mutableStateOf(false) }
    SideEffect { if (tray != null && travelling) hasCarriedInk = true }
    val glyphs = if (underLens != null && (travelling || hasCarriedInk)) rememberGlassBackdrop(crossWindow = false) else null
    val lensScene = if (underLens != null && glyphs != null) rememberCombinedBackdrop(underLens, glyphs) else underLens

    // A page drag owns its displacement immediately. Decay any remaining lead of an
    // interrupted tap so the visible lens doesn't teleport to the pager's pre-jump.
    LaunchedEffect(pagerGestures, scrub, motionEnabled) {
        pagerGestures?.interactions?.collect { interaction ->
            if (interaction is DragInteraction.Start) scrub.followPager(latestPage(), motionEnabled)
        }
    }
    // Keep the indicator on its settled destination until the pager reaches it. Distant
    // animateScrollToPage requests may lay out the penultimate page on their first frame.
    LaunchedEffect(scrub.destination, selectedRoute) {
        val destination = scrub.destination ?: return@LaunchedEffect
        if (selectedRoute != destination) {
            scrub.followPager(latestPage(), motionEnabled)
            return@LaunchedEffect
        }
        val index = routes.indexOf(destination)
        snapshotFlow { abs(latestPage() - index) < .015f && scrub.destination == destination && scrub.springFinished }.first { it }
        if (scrub.destination == destination) scrub.followPager(latestPage(), motionEnabled)
    }
    Box(modifier.fillMaxWidth()
        .windowInsetsPadding(WindowInsets.navigationBars.union(WindowInsets.displayCutout)
            .only(WindowInsetsSides.Horizontal + WindowInsetsSides.Bottom))
        .padding(start = sideInset, top = 6.dp, end = sideInset, bottom = bottomGap)
        .onGloballyPositioned { origin = it.positionInRoot() }
        .testTag("bottom_navigation")
        .then(if (compact) Modifier else Modifier.glassTouch(touch, deform = false)
        .scrubTabs(routes, anchors, { origin }, scrub, { latestPage() }, motionEnabled,
            onPickup, tick, { route -> selectTab(route, true) }) { route, position, velocity ->
            scrub.settle(route, position, routes.indexOf(route), velocity, motionEnabled)
            // Dragging the lens back to its source is not a second tap.
            if (route != currentSelection) navigate(route)
        })
    ) {
        // A stationary press keeps the ink above the lens; a pan refracts it from
        // the row's recorded draws. The row still owns every tab action.
        // The spring animates the shader aperture inside a stable display list. Only the
        // settled compact button gets a smaller backing, so every scroll frame after that
        // processes just the visible 52dp. Stop recording the tray once its child lens fades.
        val trayFrame = if (fullyCompact) Modifier.align(Alignment.BottomStart).size(compactDiameter) else Modifier.matchParentSize()
        val movingBounds = if (!fullyCompact && (compact || showingCompact)) aperture else null
        Box((tray?.capture(trayFrame) ?: trayFrame).liquidGlassSurface(backdrop, CircleShape, dark,
            touch = touch, observeTouch = false, aperture = movingBounds, appearance = appearance,
            shadowProfile = GlassShadowProfile.TabBar))
        val anchorsReady = routes.isNotEmpty() && routes.all { it in anchors }
        if (lensVisible && anchorsReady) {
            GlassTabLens(lensScene, glyphs != null, appearance, touch, scrub, anchors, routes, selectedRoute,
                pagePosition, { origin }, { collapse.value }, lift)
        }
        if (!fullyCompact || expandedHeight == 0) {
            val fade = if (compact || showingCompact) Modifier.graphicsLayer {
                alpha = (1f - 3.2f * collapse.value).coerceIn(0f, 1f)
            } else Modifier
            val rowFrame = Modifier.fillMaxWidth().onSizeChanged { expandedHeight = it.height }.then(fade)
            Row((glyphs?.capture(rowFrame) ?: rowFrame)
                .then(if (compact) Modifier.clearAndSetSemantics {} else Modifier.selectableGroup())
                .padding(start = 4.dp, end = 4.dp, top = topInset, bottom = bottomInset),
                verticalAlignment = Alignment.CenterVertically) {
                destinations.forEach { (route, label) ->
                    val selected = route == selectedRoute
                    val action = if (compact) Modifier else Modifier.testTag("nav_$route").clip(CircleShape)
                        .selectable(selected, role = Role.Tab, onClick = { selectTab(route, false) })
                    // The slot already knows its size on the first draw, before the
                    // parent can position the movable indicator from the tab anchors.
                    val firstSelection = if (!anchorsReady && selected && !compact) Modifier.drawBehind {
                        drawTabSelection(appearance.darkness, highContrast, 1.dp.toPx())
                    } else Modifier
                    Column(Modifier.weight(1f).heightIn(min = itemHeight).tabAnchor(anchors, route)
                        .then(firstSelection).then(action).padding(horizontal = 2.dp, vertical = 3.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(2.dp, Alignment.CenterVertically)) {
                        GlassTabLabel(route, label, selected, ink, motionEnabled && !highContrast)
                    }
                }
            }
        } else {
            // Scaffold keeps the expanded clearance throughout the scroll so the page never reflows.
            Spacer(Modifier.height(with(LocalDensity.current) { expandedHeight.toDp() }))
        }
        if (compact || showingCompact) {
            val label = destinations.firstOrNull { it.first == selectedRoute }?.second.orEmpty()
            val expand = { expandedByTap = true; onExpand() }
            val expandAction = if (compact) Modifier.testTag("compact_navigation").clip(CircleShape)
                .glassTouch(touch, deform = false).compactTabTouch(onPickup, tick, expand)
                .clickable(role = Role.Button) { tick(); expand() }
                .semantics { contentDescription = label } else Modifier
            Box(Modifier.align(Alignment.BottomStart).size(compactDiameter).then(expandAction)
                .graphicsLayer { alpha = (collapse.value * 1.7f - .3f).coerceIn(0f, 1f) },
                contentAlignment = Alignment.Center) { NavGlyph(selectedRoute, ink.primary) }
        }
    }
}

@Composable
private fun GlassTabLabel(route: String, label: String, selected: Boolean, ink: ColorScheme, animated: Boolean) {
    val emphasis by animateFloatAsState(if (selected) 1f else 0f, if (animated) tween(140) else snap(),
        label = "tab_selection_ink")
    val color = lerp(ink.onSurface, ink.primary, emphasis)
    Box(Modifier.testTag("nav_icon_$route")) { NavGlyph(route, color) }
    Text(label, color = color, style = MaterialTheme.typography.labelMedium, maxLines = 2, textAlign = TextAlign.Center)
}

@Composable
private fun BoxScope.GlassTabLens(
    scene: Backdrop?, carriesInk: Boolean, appearance: GlassAppearance, touch: GlassTouch, scrub: TabSelectionMotion,
    anchors: Map<String, Rect>, routes: List<String>, selectedRoute: String,
    pagePosition: () -> Float, origin: () -> Offset, collapse: () -> Float, lift: () -> Float,
) {
    val tab = anchors[selectedRoute] ?: anchors.getValue(routes.first())
    val width = with(LocalDensity.current) { (tab.width.toDp() - 2.dp).coerceAtLeast(1.dp) }
    val height = with(LocalDensity.current) { tab.height.toDp() }
    val currentPage by rememberUpdatedState(pagePosition)
    val trail = if (scene == null) null else {
        val centre = remember(scrub) { Animatable(scrub.visualPosition(currentPage()).takeIf { it.isFinite() }
            ?: routes.indexOf(selectedRoute).coerceAtLeast(0).toFloat()) }
        // Track the same visible centre through a drag, release spring or retarget.
        // Changing formulae at UP can instantaneously change the lens's aspect ratio.
        LaunchedEffect(centre) {
            val elasticity = spring<Float>(.9f, 1250f, visibilityThreshold = .001f)
            snapshotFlow { scrub.visualPosition(currentPage()) }.collect { target ->
                if (target.isFinite() && target != centre.targetValue) launch { centre.animateTo(target, elasticity) }
            }
        }
        centre
    }
    val frame = Modifier.align(AbsoluteAlignment.TopLeft).tabIndicatorOffset(width, height) {
        pagerCenter(routes, anchors, selectedRoute, scrub.visualPosition(pagePosition())) - origin()
    }.requiredSize(width, height)
    GlassTabSelectionLayers(frame, scene, carriesInk, { appearance.darkness }, touch, collapse, lift) {
        if (trail == null) 0f else .30f * abs(scrub.visualPosition(pagePosition()) - trail.value)
    }
}

@Composable
internal fun GlassTabSelectionLayers(
    frame: Modifier, scene: Backdrop?, carriesInk: Boolean, darkness: () -> Float, touch: GlassTouch,
    collapse: () -> Float, lift: () -> Float, stretch: () -> Float,
) {
    val contrast = LocalGlassContrast.current >= .5f
    // Always keep the flat selection underneath the real row, including through the last
    // frame. Moving this fill above the ink washes out the label until z-order switches.
    Box(frame.graphicsLayer {
        alpha = (1f - 3.2f * collapse()).coerceIn(0f, 1f)
    }.drawBehind { drawTabSelection(darkness(), contrast) }
        .then(if (scene == null) Modifier.indicatorTag() else Modifier))
    if (scene == null) return
    val shadowSpace = remember { LayerOutsets(10.dp) }
    Box(frame.zIndex(if (carriesInk) 1f else 0f).graphicsLayer {
        val amount = lift().coerceIn(0f, 1f)
        val along = 1f + stretch().coerceIn(0f, .17f) * amount
        scaleX = (1f + .24f * amount) * along
        val verticalLift = minOf(.31f, 17.dp.toPx() / size.height.coerceAtLeast(1f))
        scaleY = (1f + verticalLift * amount) / along
        // Composite the whole refracted copy (including its shadow) with one opacity.
        // Leave space around the capsule so its penumbra also survives fractional alpha.
        outsets = shadowSpace
        compositingStrategy = CompositingStrategy.Auto
        alpha = amount * (1f - 3.2f * collapse()).coerceIn(0f, 1f)
    }.liquidGlassSurface(scene, CircleShape, darkness() >= .5f, material = GlassMaterial.InteractiveSelection,
        touch = touch, observeTouch = false).indicatorTag())
}

private fun DrawScope.drawTabSelection(darkness: Float, contrast: Boolean, inset: Float = 0f) {
    val level = darkness.coerceIn(0f, 1f)
    val fill = when {
        contrast && level < .5f -> Color.Black.copy(alpha = .13f)
        contrast -> Color.White.copy(alpha = .24f)
        else -> lerp(Color.Black.copy(alpha = .07f), Color.White.copy(alpha = .14f), level)
    }
    val extent = Size((size.width - 2f * inset).coerceAtLeast(0f), size.height)
    drawRoundRect(fill, Offset(inset, 0f), extent, CornerRadius(extent.minDimension * .5f))
}

@Composable
private fun touchExplorationActive(): Boolean {
    val context = LocalContext.current
    val manager = remember(context) { context.getSystemService(android.view.accessibility.AccessibilityManager::class.java) }
    var active by remember(manager) { mutableStateOf(manager?.isTouchExplorationEnabled == true) }
    DisposableEffect(manager) {
        val listener = android.view.accessibility.AccessibilityManager.TouchExplorationStateChangeListener { active = it }
        manager?.addTouchExplorationStateChangeListener(listener)
        onDispose { manager?.removeTouchExplorationStateChangeListener(listener) }
    }
    return active
}

@Composable
internal fun GlassSideNavigation(
    destinations: List<Pair<String, String>>,
    selectedRoute: String,
    pagePosition: () -> Float,
    expanded: Boolean,
    dark: Boolean,
    onNavigate: (String) -> Unit,
) {
    val routes = remember(destinations) { destinations.map { it.first } }
    val anchors = remember(routes) { mutableStateMapOf<String, Rect>() }
    var origin by remember { mutableStateOf(Offset.Zero) }
    val scheme = MaterialTheme.colorScheme
    val tick = rememberGlassSelectionTick()
    val contrast = LocalGlassContrast.current >= .5f
    val fill = if (contrast) scheme.onSurface.copy(alpha = if (dark) .24f else .13f)
        else scheme.primary.copy(alpha = if (dark) .19f else .11f)
    val scroll = rememberScrollState()
    var preview by remember(routes) { mutableIntStateOf(-1) }
    val scrub = Modifier.scrubGlassChoices(routes, {
        if (scroll.canScrollForward || scroll.canScrollBackward) emptyList()
        else routes.map { anchors[it]?.translate(-origin) ?: Rect.Zero }
    }, Orientation.Vertical,
        onDrag = { _, _, index -> preview = index }, onEnd = { preview = -1 },
        onCommit = { if (routes[it] != selectedRoute) onNavigate(routes[it]) })
    Box(Modifier.fillMaxSize().verticalScroll(scroll)
        .onGloballyPositioned { origin = it.positionInRoot() }.then(scrub)) {
        val tab = anchors[selectedRoute]
        if (tab != null && routes.all { it in anchors }) {
            val width = with(LocalDensity.current) { tab.width.toDp() }
            val height = with(LocalDensity.current) { tab.height.toDp() }
            Box(Modifier.align(AbsoluteAlignment.TopLeft).tabIndicatorOffset(width, height) {
                pagerCenter(routes, anchors, selectedRoute, if (preview >= 0) preview.toFloat() else pagePosition()) - origin
            }.requiredSize(width, height).background(fill, CircleShape)
                .then(if (contrast) Modifier.border(1.5.dp, scheme.onSurface, CircleShape) else Modifier)
                .semantics { hideFromAccessibility() })
        }
        Column(Modifier.fillMaxWidth().selectableGroup()
            .padding(horizontal = if (expanded) 12.dp else 6.dp, vertical = 16.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp)) {
            destinations.forEach { (route, label) ->
                val selected = route == selectedRoute
                val icon = if (contrast) scheme.onSurface else scheme.primary
                val color = if (selected) icon else scheme.onSurface
                val weight = if (selected) FontWeight.SemiBold else FontWeight.Medium
                val frame = Modifier.fillMaxWidth().heightIn(min = 56.dp).tabAnchor(anchors, route)
                    .testTag("nav_$route").clip(CircleShape)
                    .selectable(selected, role = Role.Tab, onClick = { if (!selected) tick(); onNavigate(route) })
                    .padding(horizontal = if (expanded) 14.dp else 4.dp, vertical = 8.dp)
                if (expanded) {
                    Row(frame, verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                        NavGlyph(route, icon)
                        Text(label, color = color, fontWeight = weight, maxLines = 2)
                    }
                } else {
                    Column(frame, horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(4.dp, Alignment.CenterVertically)) {
                        NavGlyph(route, icon)
                        Text(label, color = color, fontWeight = weight, style = MaterialTheme.typography.labelMedium,
                            maxLines = 2, textAlign = TextAlign.Center)
                    }
                }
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

/** Positions and velocities are in tab intervals so an interrupted animation survives RTL
 * and changing item widths. The pager is the source of truth whenever no tap or scrub owns it. */
private class TabSelectionMotion(private val scope: CoroutineScope) {
    private var position by mutableFloatStateOf(Float.NaN)
    private var followOffset by mutableFloatStateOf(0f)
    var velocity by mutableFloatStateOf(0f)
        private set
    var dragging by mutableStateOf(false)
        private set
    var destination by mutableStateOf<String?>(null)
        private set
    var springFinished by mutableStateOf(false)
        private set
    private var animation: Job? = null

    fun visualPosition(page: Float): Float = if (position.isNaN()) page + followOffset else position

    fun dragTo(value: Float) {
        if (!dragging) {
            clear()
            dragging = true
        }
        position = value
    }

    fun settle(route: String, start: Float, index: Int, initialVelocity: Float, animated: Boolean, arrival: (() -> Unit)? = null) {
        clear()
        val end = index.toFloat()
        destination = route
        position = if (animated) start else end
        if (!animated || (abs(start - end) < .001f && abs(initialVelocity) < .01f)) {
            springFinished = true
            arrival?.invoke()
            return
        }
        velocity = initialVelocity
        animation = scope.launch {
            var pending = arrival
            animate(start, end, initialVelocity, spring(.92f, 360f, visibilityThreshold = .001f)) { value, speed ->
                position = value
                velocity = speed
                if (abs(end - value) < .12f) {
                    pending?.invoke()
                    pending = null
                }
            }
            position = end
            velocity = 0f
            springFinished = true
        }
    }

    fun followPager(page: Float, animated: Boolean) {
        val residual = visualPosition(page) - page
        val speed = velocity
        clear()
        if (!animated || !residual.isFinite() || abs(residual) < .005f) return
        followOffset = residual
        animation = scope.launch {
            animate(residual, 0f, speed, spring(1f, 600f, visibilityThreshold = .001f)) { value, v ->
                followOffset = value
                velocity = v
            }
            followOffset = 0f
            velocity = 0f
        }
    }

    fun clear() {
        animation?.cancel()
        animation = null
        position = Float.NaN
        followOffset = 0f
        velocity = 0f
        dragging = false
        destination = null
        springFinished = false
    }
}

/** The parent owns the physical sequence. The children's selectable actions stay
 * available to keyboard and accessibility services without replaying a pointer tick. */
@OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
@Composable
private fun Modifier.scrubTabs(
    routes: List<String>, anchors: Map<String, Rect>, origin: () -> Offset, scrub: TabSelectionMotion,
    page: () -> Float, motionEnabled: Boolean, pickup: () -> Unit, tick: () -> Unit, tap: (String) -> Unit,
    release: (String, Float, Float) -> Unit,
): Modifier {
    val onRelease by rememberUpdatedState(release)
    val onTap by rememberUpdatedState(tap)
    val onPickup by rememberUpdatedState(pickup)
    val currentTick by rememberUpdatedState(tick)
    val currentPage by rememberUpdatedState(page)
    return pointerInput(routes, anchors, scrub, motionEnabled) {
        awaitEachGesture {
            val down = awaitFirstDown(pass = PointerEventPass.Initial)
            down.consume()
            if (currentEvent.changes.size != 1) {
                currentEvent.changes.forEach { it.consume() }
                return@awaitEachGesture
            }
            if (routes.isEmpty() || routes.any { it !in anchors }) return@awaitEachGesture
            val offset = -origin()
            val bounds = routes.map { anchors.getValue(it).translate(offset) }
            val pressed = bounds.indexOfFirst { it.contains(down.position) }
            if (pressed < 0) return@awaitEachGesture
            val contacts = GlassChoiceContacts(bounds, down.position, pressed)
            val fingerTick = currentTick
            onPickup()
            val tracker = VelocityTracker()
            tracker.addPosition(down.uptimeMillis, down.position)
            val centers = bounds.map { it.center.x }
            val stride = if (centers.size > 1) (centers.last() - centers.first()) / routes.lastIndex else 0f
            var captured = false
            var committed = false
            try {
                while (true) {
                    val event = awaitPointerEvent(PointerEventPass.Initial)
                    val change = event.changes.firstOrNull { it.id == down.id } ?: break
                    if (event.changes.size != 1) {
                        event.changes.forEach { it.consume() }
                        break
                    }
                    if (change.isConsumed) break
                    val position = change.position
                    val delta = position - down.position
                    if (!captured && abs(delta.y) > viewConfiguration.touchSlop && abs(delta.y) > abs(delta.x)) {
                        change.consume()
                        break
                    }
                    // An UP may carry the last movement sample. A stationary release is
                    // silent, and a cancelled (consumed) pointer never reaches this code.
                    change.historical.forEach { contacts.move(it.position, fingerTick) }
                    contacts.move(position, fingerTick)
                    if (!captured && abs(stride) >= 1f && abs(delta.x) > viewConfiguration.touchSlop) {
                        captured = true
                    }
                    val index = if (abs(stride) >= 1f) ((position.x - centers.first()) / stride)
                        .coerceIn(0f, routes.lastIndex.toFloat()) else 0f
                    if (captured) {
                        scrub.dragTo(index)
                        tracker.addPosition(change.uptimeMillis, position)
                    }
                    change.consume()
                    if (!change.pressed) {
                        val target = bounds.indexOfFirst { it.contains(position) }
                        if (target >= 0) {
                            if (captured) onRelease(routes[target], index, (tracker.calculateVelocity().x / stride).coerceIn(-8f, 8f))
                            else onTap(routes[target])
                            committed = true
                        }
                        break
                    }
                }
            } finally {
                if (captured && !committed) scrub.followPager(currentPage(), motionEnabled)
            }
        }
    }
}

@Composable
@OptIn(androidx.compose.ui.ExperimentalComposeUiApi::class)
private fun Modifier.compactTabTouch(pickup: () -> Unit, tick: () -> Unit, expand: () -> Unit): Modifier {
    val onPickup by rememberUpdatedState(pickup)
    val currentTick by rememberUpdatedState(tick)
    val onExpand by rememberUpdatedState(expand)
    return pointerInput(Unit) {
        awaitEachGesture {
            val down = awaitFirstDown(pass = PointerEventPass.Initial)
            down.consume()
            if (currentEvent.changes.size != 1) {
                currentEvent.changes.forEach { it.consume() }
                return@awaitEachGesture
            }
            val center = Offset(size.width / 2f, size.height / 2f)
            val radius = minOf(size.width, size.height) / 2f
            fun inside(point: Offset) = (point - center).getDistanceSquared() <= radius * radius
            if (!inside(down.position)) return@awaitEachGesture
            val fingerTick = currentTick
            onPickup()
            var within = true
            fun track(point: Offset) {
                val next = inside(point)
                if (next && !within) fingerTick()
                within = next
            }
            while (true) {
                val event = awaitPointerEvent(PointerEventPass.Initial)
                if (event.changes.size != 1) {
                    event.changes.forEach { it.consume() }
                    break
                }
                val change = event.changes.first()
                if (change.id != down.id || change.isConsumed) break
                change.historical.forEach { track(it.position) }
                track(change.position)
                change.consume()
                if (!change.pressed) {
                    if (within) onExpand()
                    break
                }
            }
        }
    }
}
