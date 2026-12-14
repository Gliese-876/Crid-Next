package cn.crid.next.ui

import android.app.Activity
import android.net.Uri
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.background
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.DragInteraction
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.layout.*
import androidx.compose.foundation.pager.HorizontalPager
import androidx.compose.foundation.pager.rememberPagerState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.text.TextAutoSize
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.*
import androidx.compose.runtime.*
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.foundation.focusGroup
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.zIndex
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.input.nestedscroll.nestedScroll
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalLayoutDirection
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.testTag
import androidx.core.view.WindowCompat
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.hideFromAccessibility
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import cn.crid.next.core.*
import cn.crid.next.data.AppRepository
import com.kyant.backdrop.backdrops.rememberCombinedBackdrop
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.launch
import kotlinx.serialization.Serializable
import java.time.LocalDate
import java.time.LocalTime

private enum class MoreAction { MANAGE, IMPORT, EXPORT }

@Serializable
private data class CourseSelection(
    val target: CourseEditTarget,
    val semester: Semester,
    val courseId: String,
    val lesson: Lesson? = null,
    val date: String? = null,
    val start: String? = null,
    val end: String? = null,
    val week: Int? = null,
    val statuses: List<String> = emptyList(),
    val holidayName: String? = null,
) {
    fun occurrence(): Occurrence? = target.expectedCourses.firstOrNull { it.id == courseId }?.let {
        if(lesson==null||date==null||start==null||end==null||week==null)return@let null
        Occurrence(it, lesson, LocalDate.parse(date), LocalTime.parse(start), LocalTime.parse(end), week,
            statuses.map { value -> OccurrenceStatus.valueOf(value) }.toSet(), holidayName)
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CridApp(repository: AppRepository, incomingUri: Uri? = null, onIncomingConsumed: () -> Unit = {}, initialRoute: String = "today", navigationToken: Int = 0, incomingDate: String? = null, clock: java.time.Clock? = null) {
    val state by repository.state.collectAsState()
    val calendar by repository.holidays.collectAsState()
    val schedule by rememberPreparedSchedule(state, calendar)
    val systemLocale = LocalConfiguration.current.locales[0]
    val text = remember(state.settings.language, systemLocale) { UiText(state.settings.language, systemLocale) }
    val liquidGlass = state.settings.liquidGlassEnabled
    val dark = when (state.settings.theme) {
        ThemeMode.DARK -> true
        ThemeMode.LIGHT -> false
        ThemeMode.SYSTEM, ThemeMode.LIQUID_GLASS -> isSystemInDarkTheme()
    }
    val hostView = LocalView.current
    SideEffect {
        (hostView.context as? Activity)?.window?.let { window ->
            WindowCompat.getInsetsController(window, hostView).apply {
                isAppearanceLightStatusBars = !dark
                isAppearanceLightNavigationBars = !dark
            }
            window.isNavigationBarContrastEnforced = false
        }
    }
    val baseScheme = rememberAppColorScheme(dark, liquidGlass)
    val pageRoutes=remember {listOf("today","week","plans","settings")}
    val launchDate=remember(incomingDate) {incomingDate?.let {runCatching {LocalDate.parse(it)}.getOrNull()}}
    var todayDateOverride by rememberSaveable {mutableStateOf(if(initialRoute=="today")launchDate?.toString()else null)}
    var route by rememberSaveable { mutableStateOf(if(initialRoute=="timetable")"week" else initialRoute.takeIf { it in pageRoutes } ?: "today") }
    var importing by rememberSaveable { mutableStateOf(initialRoute == "import") }
    var exporting by rememberSaveable { mutableStateOf(false) }
    var pendingOpen by rememberSaveable { mutableStateOf(false) }
    val pending = remember(state.plan) {
        buildList {
            for (course in state.plan?.courses.orEmpty()) {
                for (lesson in course.lessons) if (lesson.unscheduled) add(course to lesson)
            }
        }
    }
    var selected by rememberSaveable(stateSaver = remember { editorStateSaver<CourseSelection>() }) {
        mutableStateOf<CourseSelection?>(null)
    }
    var editorTarget by rememberSaveable(stateSaver = remember { editorStateSaver<CourseEditTarget>() }) {
        mutableStateOf<CourseEditTarget?>(null)
    }
    var editorSession by rememberSaveable {mutableStateOf("")}
    var editorCommitted by rememberSaveable {mutableStateOf(false)}
    var editorDate by rememberSaveable {mutableStateOf<String?>(null)}
    var editorLessonIndex by rememberSaveable {mutableStateOf<Int?>(null)}
    var editorOrigin by remember {mutableStateOf<ModalOrigin?>(null)}
    var courseActionBusy by remember {mutableStateOf(false)}
    var courseActionError by rememberSaveable {mutableStateOf<String?>(null)}
    var managingCourses by rememberSaveable {mutableStateOf(false)}
    var activeImportOrigin by remember {mutableStateOf<ModalOrigin?>(null)}
    var activeExportOrigin by remember {mutableStateOf<ModalOrigin?>(null)}
    var selectedOrigin by remember {mutableStateOf<ModalOrigin?>(null)}
    val openImport:(ModalOrigin?)->Unit={origin -> activeImportOrigin=origin;importing=true}
    val pendingHighlight = animateFloatAsState(if(pendingOpen)1f else 0f,AppMotion.pageSpring(),label="pending_origin")
    val snackbar = remember { SnackbarHostState() }
    val scope = rememberCoroutineScope()
    val pagerState=rememberPagerState(initialPage=pageRoutes.indexOf(route).coerceAtLeast(0)) {pageRoutes.size}
    var pagerNavigation by remember {mutableStateOf<Job?>(null)}
    var navigationRequest by remember {mutableIntStateOf(0)}
    var requestedPage by remember {mutableStateOf<Int?>(null)}
    val focusManager=LocalFocusManager.current
    var focusedPage by remember { mutableStateOf<Int?>(null) }
    val keyboardController=LocalSoftwareKeyboardController.current
    LaunchedEffect(pagerState.interactionSource) {
        pagerState.interactionSource.interactions.collect { interaction ->
            if(interaction is DragInteraction.Start) {
                ++navigationRequest
                pagerNavigation?.cancel()
                pagerNavigation=null
                requestedPage=null
                focusManager.clearFocus(force=true)
                keyboardController?.hide()
            }
        }
    }
    val animate = LocalMotionEnabled.current
    val navigateTo:(String)->Unit={destination ->
        val page=pageRoutes.indexOf(destination)
        if(page>=0) {
            // An editor on the outgoing page must not pull the pager back into view
            // while the IME changes the viewport during navigation.
            if (hostView.isInTouchMode || focusedPage != null) focusManager.clearFocus(force=true)
            keyboardController?.hide()
            if(destination=="today")todayDateOverride=null
            val request=++navigationRequest
            requestedPage=page
            route=destination
            pagerNavigation?.cancel()
            pagerNavigation=scope.launch {
                try {
                    if (animate) pagerState.animateScrollToPage(page, animationSpec = AppMotion.pageSpring())
                    else pagerState.scrollToPage(page)
                }
                finally {if(navigationRequest==request)requestedPage=null}
            }
        }
    }
    // Page actions stay with the settled page; navigation responds to taps and the nearest dragged page.
    val currentRoute=pageRoutes[pagerState.settledPage]
    val navigationRoute=pageRoutes[requestedPage ?: pagerState.currentPage]
    LaunchedEffect(pagerState) {
        // Restore the selected destination, even if recreation interrupted a scroll.
        val restoredPage = pageRoutes.indexOf(route).coerceAtLeast(0)
        if (pagerState.currentPage != restoredPage || pagerState.currentPageOffsetFraction != 0f) {
            pagerState.scrollToPage(restoredPage)
        }
        snapshotFlow {Triple(pagerState.isScrollInProgress,pagerState.settledPage,requestedPage)}.collect {(scrolling,page,pending) ->
            if(!scrolling&&pending==null)route=pageRoutes[page]
        }
    }
    val showingLessons = currentRoute == "today" || currentRoute == "week" || managingCourses ||
        selected != null || editorTarget != null
    val previewDate = remember(todayDateOverride) { todayDateOverride?.let(LocalDate::parse) }
    val live = rememberScheduleClock(clock, if (showingLessons) schedule else null,
        countdown = currentRoute == "today", preview = previewDate)
    val today = live.today
    val todayDate = previewDate ?: today
    val weekDate = rememberSaveable {
        val start = if (initialRoute == "timetable" || initialRoute == "week") launchDate else null
        mutableLongStateOf((start ?: today).toEpochDay())
    }
    var lastDay by rememberSaveable { mutableLongStateOf(today.toEpochDay()) }
    LaunchedEffect(today) {
        // Follow midnight, resume and zone changes only when the previous week was live.
        // A browsed week and an explicit reminder date are independent of that choice.
        if (lastDay != today.toEpochDay()) {
            fun first(date: LocalDate) = ScheduleEngine.weekStart(date, state.settings.weekStartsSunday)
            val previous = first(LocalDate.ofEpochDay(lastDay))
            if (first(today) != previous && first(LocalDate.ofEpochDay(weekDate.longValue)) == previous) {
                weekDate.longValue = today.toEpochDay()
            }
            lastDay = today.toEpochDay()
        }
    }
    val selectTab: (String) -> Unit = { destination ->
        // A drag may preview a tab before the pager commits to it.
        if (destination == "week" && navigationRoute == destination &&
            (requestedPage != null || !pagerState.isScrollInProgress)) {
            weekDate.longValue = today.toEpochDay()
        } else {
            navigateTo(destination)
        }
    }
    val closeDetails:()->Unit={selected=null;selectedOrigin=null;courseActionError=null}
    val openEditor:(CourseEditTarget,LocalDate?,Int?,ModalOrigin?)->Unit={target,date,lessonIndex,origin ->
        editorCommitted=false
        editorSession=newId()
        editorTarget = target
        editorDate=date?.toString()
        editorLessonIndex=lessonIndex
        editorOrigin=origin
    }
    val selectCourse:(Occurrence,ModalOrigin)->Unit={occurrence,origin ->
        runCatching {
            val plan=requireNotNull(state.plan)
            val semester=requireNotNull(state.semester)
            val target=CourseEditing.editTarget(state,plan.id,occurrence.course.id)
            selected = CourseSelection(target,semester,occurrence.course.id,occurrence.lesson,
                occurrence.date.toString(),occurrence.start.toString(),occurrence.end.toString(),occurrence.week,
                occurrence.statuses.map {it.name},occurrence.holidayName)
            selectedOrigin=origin
            courseActionError=null
        }.onFailure {scope.launch {snackbar.showSnackbar(text.t("课程已更新，请重新打开。","This course has changed. Open it again."))}}
    }
    val addCourse:(ModalOrigin)->Unit={origin ->
        val plan=state.plan
        if(state.semester==null||plan==null) {
            managingCourses=false
            navigateTo("plans")
            scope.launch {snackbar.showSnackbar(text.t("请先创建学期和课表方案。","Create a term and timetable plan first."))}
        } else {
            runCatching {CourseEditing.newTarget(state,plan.id)}.onSuccess {target ->
                openEditor(target,if(currentRoute=="today")todayDate else null,null,origin)
            }.onFailure {scope.launch {snackbar.showSnackbar(text.t("无法打开课程，请重新选择课表方案。","Select a timetable plan and try again."))}}
        }
    }
    var lastInitialRoute by rememberSaveable {mutableStateOf(initialRoute)}
    var lastHandledToken by rememberSaveable {mutableIntStateOf(navigationToken)}
    var lastHandledDate by rememberSaveable {mutableStateOf(incomingDate)}
    LaunchedEffect(incomingUri) { if(incomingUri != null)openImport(null) }
    LaunchedEffect(initialRoute,navigationToken,incomingDate) {
        if(lastInitialRoute==initialRoute&&lastHandledToken==navigationToken&&lastHandledDate==incomingDate)return@LaunchedEffect
        lastInitialRoute=initialRoute
        lastHandledToken=navigationToken
        lastHandledDate=incomingDate
        when(initialRoute) {
            "import" -> openImport(null)
            "timetable", "week" -> {navigateTo("week");weekDate.longValue = (launchDate ?: today).toEpochDay()}
            "today" -> {navigateTo("today");todayDateOverride=launchDate?.toString()}
            "plans", "settings" -> navigateTo(initialRoute)
        }
    }
    val save: ((AppState) -> AppState) -> Unit = { change ->
        scope.launch {
            runCatching { repository.update(change) }.onFailure {
                snackbar.showSnackbar(text.t("保存失败，请重试。", "Could not save. Please try again."))
            }
        }
    }
    val update: (AppState) -> Unit = { next -> save { current -> applyStateChanges(state, next, current) } }
    val updateAppearance: ((Settings) -> Settings) -> Unit = { change ->
        save { current -> current.copy(settings = change(current.settings)) }
    }
    CompositionLocalProvider(LocalButtonHapticsEnabled provides state.settings.hapticFeedbackEnabled, LocalScheduleClock provides live) {
    WideColorDisplayProvider {
    MaterialExpressiveTheme(
        colorScheme = baseScheme,
        motionScheme = remember(liquidGlass) { if (liquidGlass) MotionScheme.standard() else MotionScheme.expressive() },
        shapes = remember { Shapes() },
        typography = remember { Typography() },
    ) {
        if (liquidGlass) GlassPageDragHaptics(pagerState)
        val scheme = MaterialTheme.colorScheme
        val backgroundLayer = if (liquidGlass) remember(scheme.background) { SolidColorBackdrop(scheme.background) } else null
        val scrollLayer = if (liquidGlass) rememberGlassBackdrop() else null
        val navigationBackdrop = if (backgroundLayer != null && scrollLayer != null) {
            rememberCombinedBackdrop(backgroundLayer, scrollLayer)
        } else null
        val windows = if (navigationBackdrop != null) rememberGlassWindows(navigationBackdrop) else null
        val destinations = remember(text) {
            listOf("today" to text.t("今天", "Today"), "week" to text.t("课表", "Timetable"),
                "plans" to text.t("方案", "Plans"), "settings" to text.t("设置", "Settings"))
        }
        ProvideGlassMotion(enabled = liquidGlass) {
        ProvideGlassTint(state.settings) {
        CompositionLocalProvider(LocalLiquidGlassDark provides dark.takeIf { liquidGlass }, LocalGlassWindow provides windows?.root,
            LocalGlassBackground provides backgroundLayer, LocalGlassPage provides navigationBackdrop,
            LocalGlassContrast provides glassContrastPreference(liquidGlass)) {
        BoxWithConstraints(Modifier.fillMaxSize().asWindowSource(windows?.root)
            .then(if (liquidGlass) Modifier.background(scheme.background) else Modifier)) {
        val compactHeader = maxHeight < 480.dp
        val sideNavigation = maxWidth >= 600.dp
        val expandedNavigation = maxWidth >= 840.dp
        val floatingBottomBar = liquidGlass && !sideNavigation
        val scrollThreshold = with(LocalDensity.current) { 32.dp.toPx() }
        val barScroll = remember(floatingBottomBar, navigationRoute, scrollThreshold) { GlassBarScroll(scrollThreshold) }
        Row(Modifier.fillMaxSize()) {
        if(sideNavigation) {
            val railFrame = Modifier.width(if(expandedNavigation)232.dp else 104.dp).fillMaxHeight()
            if (backgroundLayer != null && scrollLayer != null) {
                val touch = rememberGlassTouch()
                val sidebar = rememberSidebarLight(scrollLayer, backgroundLayer)
                // Extend the material to the window edges, keeping the tab hit targets inside safe insets.
                Box(sidebar.capture(railFrame.zIndex(1f))
                    .glassTouch(touch, deform = false)
                    .liquidGlassSurface(sidebar, GlassSidebarShape, dark, touch = touch, observeTouch = false)
                    .testTag("side_navigation")
                    .windowInsetsPadding(WindowInsets.safeDrawing.only(WindowInsetsSides.Vertical + WindowInsetsSides.Start))) {
                    GlassSideNavigation(destinations, navigationRoute, { pagerState.currentPage + pagerState.currentPageOffsetFraction },
                        expandedNavigation, dark, selectTab)
                }
            } else {
                MaterialSideNavigation(destinations, navigationRoute, expandedNavigation, railFrame, selectTab)
            }
        }
        Scaffold(
            modifier=Modifier.weight(1f),
            containerColor=if (liquidGlass) Color.Transparent else scheme.background,
            contentColor=scheme.onBackground,
            snackbarHost={ SnackbarHost(snackbar) },
            // Every page owns its top inset; the shell only reserves persistent navigation.
            contentWindowInsets=WindowInsets.safeDrawing.only(WindowInsetsSides.Horizontal+WindowInsetsSides.Bottom),
            bottomBar={
                if(!sideNavigation) CridBottomNavigation(
                    destinations=destinations,selectedRoute=navigationRoute,
                    pagePosition={pagerState.currentPage+pagerState.currentPageOffsetFraction},onNavigate=selectTab,
                    pagerGestures = pagerState.interactionSource,
                    backdrop=navigationBackdrop,dark=dark, minimized=barScroll.minimized, onExpand=barScroll::expand,
                )
            }
        ) { padding ->
            val direction = LocalLayoutDirection.current
            val systemBottom = if (floatingBottomBar) WindowInsets.navigationBars.union(WindowInsets.displayCutout)
                .asPaddingValues().calculateBottomPadding() else 0.dp
            val floatingClearance = if (floatingBottomBar) (padding.calculateBottomPadding() - systemBottom).coerceAtLeast(0.dp) else 0.dp
            val pagerPadding = if (!floatingBottomBar) padding else PaddingValues(
                start = padding.calculateStartPadding(direction),
                top = padding.calculateTopPadding(),
                end = padding.calculateEndPadding(direction),
                bottom = systemBottom,
            )
            val pagerFrame = if (floatingBottomBar) Modifier.fillMaxSize().nestedScroll(barScroll) else Modifier.fillMaxSize()
            val pagerBackdrop = scrollLayer?.capture(pagerFrame) ?: pagerFrame
            HorizontalPager(state=pagerState,key={pageRoutes[it]},modifier=pagerBackdrop
                .padding(pagerPadding).consumeWindowInsets(padding).testTag("main_pager")) {page ->
                val pageRoute=pageRoutes[page]
                val pageActive=page==pagerState.settledPage
                val pageInteractive=pageActive&&!pagerState.isScrollInProgress
                val pageFocus = remember { FocusRequester() }
                // A completed programmatic jump can leave keyboard focus in the departing
                // page. Rehoming it here prevents the old control from scrolling the pager
                // back into view when a theme/toolbar replacement triggers focus repair.
                LaunchedEffect(pageInteractive, requestedPage, focusedPage) {
                    if (pageInteractive && (requestedPage == null || requestedPage == page) &&
                        focusedPage != null && focusedPage != page && !hostView.isInTouchMode) {
                        pageFocus.requestFocus()
                    }
                }
                var moreActions by remember {mutableStateOf(false)}
                var pendingMoreAction by remember {mutableStateOf<MoreAction?>(null)}
                val moreOrigin=rememberModalOrigin()
                val menuSource = if (liquidGlass && (pageRoute == "today" || pageRoute == "week")) remember { GlassMenuSource() } else null
                val addCourseOrigin=rememberModalOrigin()
                val importOrigin=rememberModalOrigin()
                val exportOrigin=rememberModalOrigin()
                val pendingOrigin=rememberModalOrigin()
                LaunchedEffect(pageInteractive) {if(!pageInteractive){pendingMoreAction=null;moreActions=false}}
                val chooseMoreAction:(MoreAction)->Unit={action ->
                    if(moreActions&&pageInteractive) {pendingMoreAction=action;moreActions=false}
                }
                val agendaScroll = if (pageRoute == "today") rememberScrollState() else null
                // Neighboring pages remain visible during a drag without duplicating TalkBack targets.
                PageChrome(Modifier.fillMaxSize().focusRequester(pageFocus).onFocusChanged {
                    if (it.hasFocus) focusedPage = page else if (focusedPage == page) focusedPage = null
                }.focusProperties {
                    onEnter = { if (page != (requestedPage ?: pagerState.settledPage)) cancelFocusChange() }
                }.focusGroup().testTag("page_$pageRoute").semantics {
                    if(!pageActive)hideFromAccessibility()
                }, underlap = pageRoute in listOf("today", "plans", "settings"), scrollingColumn = agendaScroll, header = {
                Column(Modifier.fillMaxWidth().testTag(if(pageActive)"route_toolbar" else "route_toolbar_$pageRoute")) {
                Row(Modifier.fillMaxWidth().statusBarsPadding().padding(start = 20.dp, end = 10.dp,
                    top = if (compactHeader) 6.dp else 20.dp, bottom = 6.dp),
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                    val titleStyle = when {
                        compactHeader -> MaterialTheme.typography.headlineSmall
                        liquidGlass -> MaterialTheme.typography.headlineLarge
                        else -> MaterialTheme.typography.headlineLargeEmphasized
                    }
                    VisualCenterText(destinations[page].second,
                        modifier = alignByVisualCenter(Modifier.weight(1f)).semantics { heading() }
                            .testTag(if (pageActive) "route_header" else "route_header_$pageRoute"),
                        style = titleStyle, fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    PageToolbarActions(menuSource) {
                    val actionColors = MaterialTheme.colorScheme
                    if (pageRoute in listOf("today", "week") && pending.isNotEmpty()) PageToolbarButton(
                        onClick = { if (pageInteractive) { pendingOrigin.capture(); pendingOpen = true } },
                        modifier = Modifier.alignBy { it.measuredHeight / 2 }.size(48.dp)
                            .drawBehind { drawCircle(actionColors.primaryContainer.copy(alpha = pendingHighlight.value.coerceIn(0f, 1f))) }
                            .modalOrigin(pendingOrigin)
                            .testTag(if (pageActive) "pending_lessons" else "pending_lessons_$pageRoute")
                            .semantics {
                                contentDescription = text.t("${pending.size} 项待排时间",
                                    englishCount(pending.size, "unscheduled class meeting"))
                            }
                    ) {
                        BadgedBox(badge={Badge {VisualCenterText(pending.size.toString(),Modifier.centerVisualText())}}) {AppGlyph("time",actionColors.onSurface)}
                    }
                    if(pageRoute in listOf("today","week")) {
                        PrimaryToolbarAction("add", onClick = {
                            if (pageInteractive) { addCourseOrigin.capture(); addCourse(addCourseOrigin) }
                        }, modifier = alignByVisualCenter(Modifier.size(48.dp)).modalOrigin(addCourseOrigin)
                            .testTag(if (pageActive) "action_add_course" else "action_add_course_$pageRoute")
                            .semantics { contentDescription = text.t("新增课程", "Add course") })
                        Box(menuSource?.trackTrigger(alignByVisualCenter()) ?: alignByVisualCenter()) {
                            PageToolbarButton(onClick={if(pageInteractive){moreOrigin.capture();moreActions=true}},modifier=Modifier.size(48.dp).modalOrigin(moreOrigin).testTag(if(pageActive)"action_more" else "action_more_$pageRoute").semantics {contentDescription=text.t("更多操作","More actions")}) {
                                AppGlyph("more", actionColors.onSurface)
                            }
                            AnimatedOverflowMenu(expanded=moreActions&&pageInteractive,source=menuSource,onDismissRequest={moreActions=false},onClosed={
                                val action=pendingMoreAction
                                pendingMoreAction=null
                                if(pageInteractive)when(action) {
                                    MoreAction.MANAGE -> managingCourses=true
                                    MoreAction.IMPORT -> openImport(moreOrigin)
                                    MoreAction.EXPORT -> {activeExportOrigin=moreOrigin;exporting=true}
                                    null -> Unit
                                }
                            },modifier=Modifier.testTag("more_menu_$pageRoute")) { canScrub ->
                                OverflowMenuOptions(listOf(
                                    OverflowOption(MoreAction.MANAGE, text.t("管理课程", "Manage courses"), "edit",
                                        "action_manage_courses", state.plan != null),
                                    OverflowOption(MoreAction.IMPORT, text.t("导入课表", "Import timetable"), "import",
                                        if (pageActive) "action_import" else "action_import_$pageRoute"),
                                    OverflowOption(MoreAction.EXPORT, text.t("导出课表", "Export timetable"), "export",
                                        if (pageActive) "action_export" else "action_export_$pageRoute", state.plan != null)),
                                    canScrub, chooseMoreAction)
                            }
                        }
                    } else {
                        PageToolbarButton(onClick = {
                            if (pageInteractive) { importOrigin.capture(); openImport(importOrigin) }
                        }, modifier = alignByVisualCenter(Modifier.size(48.dp)).modalOrigin(importOrigin)
                            .testTag(if (pageActive) "action_import" else "action_import_$pageRoute")
                            .semantics { contentDescription = text.t("导入", "Import") }) { AppGlyph("import", actionColors.onSurface) }
                        PageToolbarButton(onClick={if(pageInteractive){exportOrigin.capture();activeExportOrigin=exportOrigin;exporting=true}},enabled=state.plan != null,modifier=alignByVisualCenter(Modifier.size(48.dp)).modalOrigin(exportOrigin).testTag(if(pageActive)"action_export" else "action_export_$pageRoute").semantics {contentDescription=text.t("导出","Export")}) {
                            AppGlyph("export",if(state.plan!=null)actionColors.onSurface else actionColors.onSurface.copy(alpha=.38f))
                        }
                    }
                    }
                }
                if(repository.storageNeedsRecovery)Surface(color=scheme.errorContainer) {
                    Text(text.t("已保存的课表暂时无法读取，原文件已保留。请先备份应用数据后恢复课表。","Saved timetables could not be read. The original file is preserved. Back up app data before restoring your timetable."),modifier=Modifier.fillMaxWidth().padding(16.dp),style=MaterialTheme.typography.bodySmall,color=scheme.onErrorContainer)
                }
                if (pageRoute == "today") TodayDate(todayDate, text)
                }
                }) {
                val readingPage = pageRoute == "plans" || pageRoute == "settings"
                Box(Modifier.fillMaxSize().testTag("page_content_$pageRoute"), contentAlignment = Alignment.TopCenter) {
                    val frame = if (readingPage) Modifier.widthIn(max = 760.dp) else Modifier
                    Box(frame.fillMaxSize()) {
                    CompositionLocalProvider(LocalFloatingNavigationPadding provides floatingClearance) {
                        when(pageRoute) {
                            "today" -> TodayScreen(state,calendar,todayDate,today,live.value.toLocalTime(),text,
                                {navigateTo("plans")},{openImport(null)},selectedOrigin,agendaScroll,schedule,selectCourse)
                            "week" -> WeekScreen(state,schedule,weekDate,today,text,
                                {navigateTo("plans")},{openImport(null)},selectedOrigin,selectCourse)
                            "plans" -> PlansScreen(state,text,update,openImport)
                            else -> SettingsScreen(state, calendar, text, update, updateAppearance) {
                                repository.refreshHolidays(force = true)
                            }
                        }
                    }
                    }
                }
                }
            }
        }
        }
        }
        if(importing) ImportDialog(repository,state,text,incomingUri,onIncomingConsumed,{importing=false},{navigateTo("plans");importing=false},origin=activeImportOrigin)
        if(exporting) ExportDialog(state,calendar,text,{exporting=false},origin=activeExportOrigin)
        if(managingCourses)CourseManagerSheet(state.plan?.courses.orEmpty(),text,onDismiss={managingCourses=false},onSelectCourse={course ->
            runCatching {
                val target=CourseEditing.editTarget(state,requireNotNull(state.plan).id,course.id)
                selected = CourseSelection(target,requireNotNull(state.semester),course.id)
                selectedOrigin=null
                courseActionError=null
                managingCourses=false
            }.onFailure {scope.launch {snackbar.showSnackbar(text.t("课程已更新，请重新打开。","This course has changed. Open it again."))}}
        },onAddCourse=addCourse,semester=state.semester)
        if(pendingOpen)PendingLessonsSheet(pending,state.semester,text,onDismiss={pendingOpen=false},onCourse={course ->
            runCatching {
                val target=CourseEditing.editTarget(state,requireNotNull(state.plan).id,course.id)
                selected = CourseSelection(target,requireNotNull(state.semester),course.id)
                selectedOrigin=null
                courseActionError=null
                pendingOpen=false
            }.onFailure {scope.launch {snackbar.showSnackbar(text.t("课程已更新，请重新打开。","This course has changed. Open it again."))}}
        })
        selected?.let { selection ->
            val exam = selection.target.expectedCourses.firstOrNull()?.isExam == true
            val remove:(String?,Int?)->Unit={courseId,lessonIndex ->
                if(!courseActionBusy) {
                    courseActionBusy=true
                    courseActionError=null
                    scope.launch {
                        try {
                            if(courseId!=null&&lessonIndex!=null)repository.deleteLesson(selection.target,courseId,lessonIndex)
                            else repository.deleteCourse(selection.target)
                            closeDetails()
                            scope.launch {
                                snackbar.showSnackbar(when {
                                    exam -> text.t("已删除考试安排", "Exam deleted", "已刪除考試安排")
                                    courseId != null -> text.t("已删除授课安排", "Arrangement deleted")
                                    else -> text.t("已删除课程", "Course deleted")
                                })
                            }
                        } catch(cancelled:kotlinx.coroutines.CancellationException) {
                            throw cancelled
                        } catch(failure:Exception) {
                            courseActionError=when(failure) {
                                is CourseEditConflictException -> text.t("课程或课表方案已变更，请重新打开后再删除。","The course or timetable plan has changed. Open the course again before deleting it.")
                                else -> text.t("删除失败，请重试。","Could not delete. Please try again.")
                            }
                        } finally {courseActionBusy=false}
                    }
                }
            }
            CourseDetailsSheet(selection.target.expectedCourses,selection.occurrence(),selection.semester,text,
                onDismiss=closeDetails,
                onEditCourse={origin -> openEditor(selection.target,null,null,origin)},
                onEditLesson={courseId,lessonIndex,origin ->
                    val preceding=selection.target.expectedCourses.takeWhile {it.id!=courseId}.sumOf {it.lessons.size}
                    openEditor(selection.target,null,preceding+lessonIndex,origin)
                },
                onDeleteCourse={remove(null,null)},onDeleteLesson={courseId,lessonIndex -> remove(courseId,lessonIndex)},
                actionBusy=courseActionBusy,actionError=courseActionError)
        }
        editorTarget?.let { target ->
            CourseEditorDialog(state,target,text,onDismiss={
                    editorTarget=null;editorOrigin=null
                    if(editorCommitted)closeDetails()
                    editorCommitted=false
                },
                onSave={captured,draft ->
                    repository.saveCourse(captured,draft)
                    editorCommitted=true
                    scope.launch { snackbar.showSnackbar(if (draft.isExam) text.t("已保存考试安排", "Exam saved", "已儲存考試安排")
                        else text.t("已保存课程","Course saved")) }
                },initialDate=editorDate?.let(LocalDate::parse),origin=editorOrigin,sessionId=editorSession,initialLessonIndex=editorLessonIndex)
        }
        }
        }
        }
    }
    }
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable private fun PendingLessonsSheet(pending:List<Pair<Course,Lesson>>,semester:Semester?,text:UiText,onDismiss:()->Unit,onCourse:(Course)->Unit) {
    AppBottomSheet(onDismissRequest=onDismiss) {
        WindowColorProvider {
        MatchBottomSheetSystemBars()
        Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=20.dp).padding(bottom=32.dp).testTag("pending_details"),verticalArrangement=Arrangement.spacedBy(12.dp)) {
            Text(text.t("待排时间","Awaiting a time"),style=MaterialTheme.typography.headlineSmall,fontWeight=FontWeight.Bold)
            pending.groupBy { it.first.identityKey() }.values.forEach {records ->
                Column(Modifier.fillMaxWidth(),verticalArrangement=Arrangement.spacedBy(10.dp)) {
                    Text(courseNameSpacing(records.first().first.name),style=MaterialTheme.typography.titleMedium,fontWeight=FontWeight.SemiBold)
                    records.map {it.second}.distinct().sortedBy {it.weeks.minOrNull() ?: Int.MAX_VALUE}.forEach {lesson -> TeachingRecord(lesson,semester,text) }
                    TextButton(onClick=hapticClick { onCourse(records.first().first) }) {VisualCenterText(text.t("查看课程","View course"),Modifier.centerVisualText())}
                }
            }
        }
        }
    }
}

@Composable private fun missingSchedule(state:AppState,text:UiText,onPlans:()->Unit,onImport:()->Unit):Boolean {
    return when {
        state.semester==null -> { EmptyPanel(text.t("从一个学期开始","Start with a semester"),text.t("安排好学期，再把课程放进日常","Set up your semester, then bring in your classes"),text.t("创建学期","Create semester"),onPlans,illustration=IllustrationScene.PLANNING);true }
        state.plan==null -> { EmptyPanel(text.t("还没有课表方案","Your timetable starts here"),text.t("导入一份课表，或在方案中创建空白课表","Import a timetable or create a blank plan"),text.t("导入课表","Import timetable"),onImport,illustration=IllustrationScene.PLANNING);true }
        else -> false
    }
}

@Composable
internal fun rememberPreparedSchedule(state: AppState, calendar: HolidayCalendar): Lazy<PreparedSchedule?> {
    val semester = state.semester
    val plan = state.plan
    val settings = state.settings
    // Today and Timetable share one index. Opening Settings or Plans alone never builds it.
    return remember(semester, plan, settings.weekStartsSunday, settings.showOutOfWeek,
        settings.holidaysEnabled, settings.makeupMode, if (settings.holidaysEnabled) calendar.days else null) {
        lazy(LazyThreadSafetyMode.NONE) {
            if (semester != null && plan != null) ScheduleEngine.prepare(semester, plan, settings, calendar) else null
        }
    }
}

@Composable
private fun TodayDate(date: LocalDate, text: UiText) {
    val ink = when {
        LocalPageChromeAppearance.current == null -> MaterialTheme.colorScheme.onSurfaceVariant
        LocalGlassContrast.current >= .5f -> LocalContentColor.current
        else -> LocalContentColor.current.copy(alpha = .82f)
    }
    Text(text.date(date), modifier = Modifier.padding(start = 20.dp, end = 20.dp, bottom = 12.dp).testTag("today_date"),
        style = MaterialTheme.typography.bodyMedium, color = ink)
}

@Composable internal fun TodayScreen(
    state: AppState, calendar: HolidayCalendar, date: LocalDate, today: LocalDate, now: LocalTime,
    text: UiText, onPlans: () -> Unit, onImport: () -> Unit, selectedOrigin: ModalOrigin?,
    headerScroll: ScrollState? = null, schedule: PreparedSchedule? = rememberPreparedSchedule(state, calendar).value,
    onSelect: (Occurrence, ModalOrigin) -> Unit,
) {
    val semester = state.semester
    val live = LocalScheduleClock.current
    val agenda = remember(schedule, date, today, live) {
        val events = if (live != null && live.schedule === schedule && date == today) live.occurrences
            else schedule?.occurrences(date).orEmpty()
        DayAgenda(date, events) {
            schedule?.nextTeachingDayAfter(date).orEmpty()
        }
    }
    Column(Modifier.fillMaxSize()) {
        // Standalone Today screens keep the date here; the app shell pins it beside the toolbar.
        if (headerScroll == null) TodayDate(date, text)
        Column(Modifier.weight(1f).fillMaxWidth().testTag("today_scroll").verticalScroll(headerScroll ?: rememberScrollState())
            .padding(start = 14.dp, end = 14.dp, top = LocalFloatingToolbarPadding.current),
            horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.spacedBy(10.dp)) {
            if(!missingSchedule(state,text,onPlans,onImport)) {
                val localClock = live?.instant
                val status = remember(agenda, today, now, localClock) { agenda.status(today, now, localClock) }
                val term = requireNotNull(semester)
                val week = remember(term, date, state.settings.weekStartsSunday) {
                    ScheduleEngine.weekNumber(term, date, state.settings.weekStartsSunday)
                }
                Box(Modifier.widthIn(max=720.dp).fillMaxWidth()) {TodayStatusCard(status,week,text,onSelect)}
                if (agenda.items.isEmpty()) {
                    Box(Modifier.widthIn(max=480.dp).fillMaxWidth().padding(vertical=16.dp).testTag("today_rest_illustration")) {
                        AppIllustration(IllustrationScene.REST,Modifier.height(180.dp))
                    }
                } else Box(Modifier.widthIn(max=720.dp).fillMaxWidth()) {
                    TodayAgenda(agenda, term.periods, text, selectedOrigin, remember(agenda, status.current) { status.current }, onSelect)
                }
            }
            Spacer(Modifier.height(12.dp + LocalFloatingNavigationPadding.current))
        }
    }
}

@Composable private fun WeekSwitcher(state:AppState,first:LocalDate,text:UiText,motion:WeekMotion,onWeek:(Int)->Unit,onCurrent:()->Unit) {
    val last = first.plusDays(6)
    val week = remember(state.semester, first, state.settings.weekStartsSunday) {
        state.semester?.let { semester ->
            // The first teaching week may begin partway through the displayed week.
            val date = LocalDate.parse(semester.startDate).coerceIn(first, last)
            ScheduleEngine.weekNumber(semester, date, state.settings.weekStartsSunday)
        }
    }
    val glass = LocalLiquidGlassDark.current != null && LocalGlassBackground.current != null
    val background = if (glass) Color.Transparent else MaterialTheme.colorScheme.surface
    Box(Modifier.fillMaxWidth().background(background).weekSwipe(motion, onWeek)
        .padding(horizontal=14.dp).padding(bottom=4.dp).testTag("week_switcher"), contentAlignment = Alignment.Center) {
        val maxWidth = 220.dp * LocalDensity.current.fontScale.coerceIn(1f, 1.5f)
        val width = if (glass) Modifier.widthIn(max = maxWidth).fillMaxWidth().testTag("week_glass_controls")
            else Modifier.widthIn(max = 420.dp).fillMaxWidth().height(IntrinsicSize.Min)
        Row(width, horizontalArrangement = Arrangement.spacedBy(2.dp), verticalAlignment = Alignment.CenterVertically) {
            PageToolbarActions(shadowProfile = GlassShadowProfile.TabBar) {
                WeekArrow(false, text, glass) { onWeek(-1) }
                val range = "${first.monthValue}.${first.dayOfMonth} – ${last.monthValue}.${last.dayOfMonth}"
                val label: @Composable RowScope.() -> Unit = {
                    Column(horizontalAlignment = Alignment.CenterHorizontally) {
                        VisualCenterText(if (week != null) text.t("第 $week 周", "Week $week") else text.t("回到本周", "This week"),
                            fontWeight = FontWeight.Bold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                        VisualCenterText(range, style = MaterialTheme.typography.labelSmall,
                            color = if (glass) MaterialTheme.colorScheme.onSurfaceVariant else LocalContentColor.current,
                            maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                }
                val frame = Modifier.weight(1f).heightIn(min = 48.dp).testTag("week_current")
                if (glass) TextButton(onClick = hapticClick(onCurrent), modifier = frame, content = label)
                else FilledTonalButton(onClick = hapticClick(onCurrent), modifier = frame,
                    shapes = ButtonDefaults.shapes(shape = MaterialTheme.shapes.extraSmall, pressedShape = MaterialTheme.shapes.large),
                    contentPadding = PaddingValues(horizontal = 4.dp, vertical = 6.dp), content = label)
                WeekArrow(true, text, glass) { onWeek(1) }
            }
        }
    }
}

@Composable private fun WeekScreen(
    state: AppState, schedule: PreparedSchedule?, date: MutableLongState, today: LocalDate, text: UiText,
    onPlans: () -> Unit, onImport: () -> Unit, selectedOrigin: ModalOrigin?, onSelect: (Occurrence, ModalOrigin) -> Unit,
) {
    // Keep the selected week in saved state without making the entire app observe every page turn.
    val first = remember(date.longValue, state.settings.weekStartsSunday) {
        ScheduleEngine.weekStart(LocalDate.ofEpochDay(date.longValue), state.settings.weekStartsSunday)
    }
    val motion = rememberWeekMotion(first)
    val changeWeek: (Int) -> Unit = { date.longValue += it * 7L }
    val scrollState = rememberScrollState()
    Column(Modifier.fillMaxSize()) {
        WeekSwitcher(state, first, text, motion, changeWeek) { date.longValue = today.toEpochDay() }
        BoxWithConstraints(Modifier.weight(1f).fillMaxWidth().padding(horizontal = 14.dp)
            .padding(bottom = if (schedule == null) LocalFloatingNavigationPadding.current else 0.dp)) {
            if (missingSchedule(state, text, onPlans, onImport)) return@BoxWithConstraints
            val density = LocalDensity.current
            val fontScale = density.fontScale.coerceAtLeast(1f)
            val columns = remember(maxWidth, fontScale) { timetableColumns(maxWidth.value, 7, fontScale) }
            val periods = requireNotNull(state.semester).periods
            val prepared = requireNotNull(schedule)
            val tileMeasurer = rememberWeekTileMetrics(prepared)
            val breaks = state.settings.timetableBreakDisplay
            val axes = remember(periods, breaks, fontScale, density.density) {
                WeekAxisCache(periods, breaks, fontScale, density.density)
            }
            WithTimetableDigits {
                WeekPages(first, motion) { displayFirst ->
                    val dates = remember(displayFirst) { List(7) { displayFirst.plusDays(it.toLong()) } }
                    WeekGrid(dates, today, prepared, tileMeasurer, columns, axes, text, selectedOrigin, onSelect,
                        bodyScrollState = scrollState, motion = motion, onWeekSwipe = changeWeek)
                }
            }
        }
    }
}

@Composable private fun WeekArrow(next: Boolean, text: UiText, glass: Boolean, onClick: () -> Unit) {
    val frame = Modifier.testTag(if(next)"week_next" else "week_previous").semantics {
        contentDescription=if(next)text.t("下一周","Next week")else text.t("上一周","Previous week")
    }
    val glyph = if (next) "next" else "previous"
    if (glass) PageToolbarButton(onClick, frame.size(48.dp)) {
        AppGlyph(glyph, MaterialTheme.colorScheme.primary)
    } else FilledTonalIconButton(
        onClick = hapticClick(onClick),
        modifier = frame.width(52.dp).fillMaxHeight(),
        shapes = if (next) IconButtonDefaults.shapes(ButtonGroupDefaults.connectedTrailingButtonShape,
            ButtonGroupDefaults.connectedTrailingButtonPressShape)
        else IconButtonDefaults.shapes(ButtonGroupDefaults.connectedLeadingButtonShape,
            ButtonGroupDefaults.connectedLeadingButtonPressShape),
    ) { AppGlyph(glyph, LocalContentColor.current) }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable private fun WeekGrid(
    dates: List<LocalDate>, today: LocalDate, schedule: PreparedSchedule, tileMeasurer: WeekTileMetrics,
    columns: TimetableColumns, axes: WeekAxisCache, text: UiText,
    selectedOrigin: ModalOrigin?, onSelect: (Occurrence, ModalOrigin) -> Unit,
    bodyScrollState: ScrollState, motion: WeekMotion, onWeekSwipe: (Int) -> Unit,
) {
    val live = LocalScheduleClock.current
    val days = remember(schedule, dates, today, live) {
        dates.map { date -> if (date == today && live != null && live.schedule === schedule) live.occurrences else schedule.occurrences(date) }
    }
    val isEmpty=days.all {it.isEmpty()}
    val fontScale = axes.fontScale
    val periods = axes.periods
    val breaks = axes.breaks
    val breakInset = axes.breakInset
    val layouts = remember(days) { days.map(::timetableGroups) }
    val axis = remember(layouts, axes) {
        axes.resolve(buildSet { layouts.forEach { day -> day.mapTo(this) { it.span } } })
    }
    val periodPositions = axis.periodPositions
    val breakPositions = remember(breaks, axis) {
        breaks.associateWith { (axis.y(it.span.start) + breakInset) to (axis.y(it.span.end) - breakInset) }
    }
    val restDays = remember(schedule, dates) { dates.map(schedule::isHoliday) }
    val lineColor = MaterialTheme.colorScheme.outlineVariant.copy(alpha = .48f)
    val todayShade = MaterialTheme.colorScheme.primary.copy(alpha = .065f)
    val holidayShade=MaterialTheme.colorScheme.onSurface.copy(alpha=.03f)
    val holidayHatch=MaterialTheme.colorScheme.onSurface.copy(alpha=.075f)
    val breakBackground = if (breakPositions.isEmpty()) Modifier else {
        val breakShade = MaterialTheme.colorScheme.secondary.copy(alpha = .10f)
        Modifier.drawBehind {
            breakPositions.values.forEach { (start, end) ->
                drawRoundRect(breakShade, Offset(0f, start.dp.toPx()), Size(size.width, (end - start).dp.toPx()),
                    CornerRadius(6.dp.toPx()))
            }
        }
    }
    var selectedGroup by remember(dates) {mutableStateOf<TimetableGroup?>(null)}
    var groupOrigin by remember(dates) {mutableStateOf<ModalOrigin?>(null)}
    val headerHeight=(56*fontScale).dp
    val headerColor = if (LocalLiquidGlassDark.current == null) MaterialTheme.colorScheme.surface else Color.Transparent
    Box(Modifier.fillMaxSize().testTag("week_grid")) {
        val dateDiameter=minOf(columns.dayWidth,32f*fontScale.coerceAtMost(1.2f))
        val dateFontSize=minOf(14f,dateDiameter/(1.5f*fontScale))
        val scrollState=rememberScrollState()
        val gridModifier=if(columns.scrolls)Modifier.horizontalScroll(scrollState).testTag("narrow_grid_scroll") else Modifier
        Column(gridModifier.width(columns.contentWidth.dp).fillMaxHeight()) {
            Row(Modifier.width(columns.contentWidth.dp).height(headerHeight).background(headerColor).weekSwipe(motion, onWeekSwipe).testTag("week_grid_header"),horizontalArrangement=Arrangement.spacedBy(columns.gap.dp)) {
                Column(Modifier.width(columns.timeWidth.dp).fillMaxHeight(), horizontalAlignment = Alignment.CenterHorizontally) {
                    Text(text.t("节次","Period"),fontSize=10.sp,lineHeight=12.sp,color=MaterialTheme.colorScheme.onSurfaceVariant,maxLines=1)
                    if (today in dates && live != null && live.current.isNotEmpty()) {
                        val exam = live.current.any { it.course.isExam }
                        Spacer(Modifier.height(6.dp))
                        Text(if (exam) text.t("考试中", "Exam", "考試中") else text.t("上课中", "Now", "上課中"),
                            modifier = Modifier.testTag("week_in_progress")
                                .background(MaterialTheme.colorScheme.primary, RoundedCornerShape(6.dp))
                                .padding(horizontal = 3.dp, vertical = 3.dp)
                                .semantics { contentDescription = text.inProgressLabel(exam) },
                            fontSize = 10.sp, lineHeight = 12.sp, fontWeight = FontWeight.Bold,
                            autoSize = TextAutoSize.StepBased(minFontSize = 8.sp, maxFontSize = 10.sp),
                            softWrap = false, maxLines = 1, color = MaterialTheme.colorScheme.onPrimary)
                    }
                }
                dates.forEachIndexed {index,date ->
                    val rests=restDays[index]
                    Column(Modifier.width(columns.dayWidth.dp).fillMaxHeight().testTag("header_day_$index").semantics {if(rests)contentDescription=text.date(date)+text.t("，休假","; holiday")},horizontalAlignment=Alignment.CenterHorizontally) {
                        val isToday = date == today
                        Text(text.weekday(date), fontSize = 11.sp, lineHeight = 14.sp, maxLines = 1,
                            fontWeight = if (isToday) FontWeight.Bold else FontWeight.Medium,
                            overflow = TextOverflow.Ellipsis,
                            color = if (isToday) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant)
                        Spacer(Modifier.height(2.dp))
                        Box(Modifier.size(dateDiameter.dp).background(if(isToday)MaterialTheme.colorScheme.primary else Color.Transparent,CircleShape)
                            .then(if(isToday)Modifier.testTag("current_day") else Modifier),contentAlignment=Alignment.Center) {
                            VisualCenterText(date.dayOfMonth.toString(),modifier=Modifier.centerVisualText(),fontSize=dateFontSize.sp,lineHeight=(dateFontSize*1.2f).sp,fontWeight=FontWeight.Bold,
                                color=if(isToday)MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurface,maxLines=1)
                        }
                    }
                }
            }
            val body:@Composable ()->Unit={
                Row(Modifier.width(columns.contentWidth.dp).height(axis.height.dp).then(breakBackground),
                    horizontalArrangement = Arrangement.spacedBy(columns.gap.dp)) {
                    Box(Modifier.width(columns.timeWidth.dp).fillMaxHeight().testTag("time_axis")) {
                        periods.forEachIndexed {index,period ->
                            val (start,end)=periodPositions[index]
                            Column(Modifier.offset(y=start.dp).height((end-start).dp).fillMaxWidth().testTag("time_period_${period.number}").centerVisualText(),horizontalAlignment=Alignment.CenterHorizontally,verticalArrangement=Arrangement.Center) {
                                VisualCenterText(period.number.toString(),fontSize=12.sp,lineHeight=15.sp,fontWeight=FontWeight.SemiBold,color=MaterialTheme.colorScheme.onSurface,maxLines=1)
                                VisualCenterText(period.start,fontSize=9.sp,lineHeight=11.sp,color=MaterialTheme.colorScheme.onSurfaceVariant,maxLines=1)
                                VisualCenterText(period.end,fontSize=9.sp,lineHeight=11.sp,color=MaterialTheme.colorScheme.onSurfaceVariant,maxLines=1)
                            }
                        }
                        breakPositions.forEach { (rest, position) ->
                            val (start, end) = position
                            TimetableBreakLabel(rest, text, Modifier.offset(y = start.dp).height((end - start).dp).fillMaxWidth())
                        }
                    }
                    dates.indices.forEach {index ->
                        val layout=layouts[index]
                        val rests=restDays[index]
                        Box(Modifier.width(columns.dayWidth.dp).fillMaxHeight().testTag("week_day_$index").clip(RoundedCornerShape(8.dp)).drawBehind {
                            if (dates[index] == today) drawRect(todayShade)
                            if(rests) {
                                drawRect(holidayShade)
                                drawHolidayHatch(holidayHatch)
                            }
                            periodPositions.forEach {(start,_) -> val y=start.dp.toPx();drawLine(lineColor,Offset(0f,y),Offset(size.width,y),.5.dp.toPx())}
                        }) {
                            layout.forEachIndexed {groupIndex,group ->
                                val tile = Modifier.offset(y = axis.y(group.span.start).dp)
                                    .testTag("course_tile_${index}_$groupIndex")
                                WeekEventBlock(group, text, columns.dayWidth.dp, axis.lessonHeight(group.span).dp,
                                    tileMeasurer, tile, if (selectedGroup != null) groupOrigin else selectedOrigin) { visible, origin ->
                                    if (visible.courses.size > 1) {
                                        groupOrigin = origin
                                        selectedGroup = visible
                                    } else onSelect(visible.representative, origin)
                                }
                            }
                        }
                    }
                }
            }
            Box(Modifier.weight(1f).fillMaxWidth().verticalScroll(bodyScrollState).testTag("week_grid_body")
                .padding(bottom = 12.dp + LocalFloatingNavigationPadding.current)) {
                val emptyTitle = text.t("这一周没有课程", "An open week", "這一週沒有課程")
                when {
                    isEmpty && breaks.isEmpty() -> EmptyPanel(emptyTitle,
                        text.t("可以切换周次，或添加新的课程安排", "Browse another week or add a course"), "", {})
                    isEmpty -> Column {
                        Text(emptyTitle, Modifier.padding(start = 4.dp, bottom = 12.dp), style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant)
                        body()
                    }
                    else -> body()
                }
            }
        }
    }
    selectedGroup?.let {group ->
        AppBottomSheet(onDismissRequest={selectedGroup=null;groupOrigin=null}) {
            WindowColorProvider {
            MatchBottomSheetSystemBars()
            Column(Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(horizontal=20.dp).padding(bottom=32.dp).testTag("course_group_details"),verticalArrangement=Arrangement.spacedBy(12.dp)) {
                val title = when {
                    group.representative.course.isExam -> text.t("同时段的安排", "Overlapping events", "同時段的安排")
                    group.hasConflict -> text.t("同时段的课程", "Overlapping classes")
                    else -> text.t("课程安排", "Course arrangements")
                }
                Text(title, style = MaterialTheme.typography.headlineSmall, fontWeight = FontWeight.Bold)
                group.previewOrder.forEach {course ->
                    val item=course.representative
                    Surface(onClick=hapticClick { selectedGroup=null;groupOrigin?.let {onSelect(item,it)} },shape=RoundedCornerShape(16.dp),color=MaterialTheme.colorScheme.surfaceContainerLow,modifier=Modifier.fillMaxWidth()) {
                        Column(Modifier.examPattern(item.course.isExam).padding(16.dp),verticalArrangement=Arrangement.spacedBy(5.dp)) {
                            item.badge?.let { EventBadge(it, text) }
                            if (live != null && course.occurrences.any { live.current.includes(it) }) InProgressBadge(text, item.course.isExam)
                            Text(courseNameSpacing(item.course.name),style=MaterialTheme.typography.titleMedium,fontWeight=FontWeight.SemiBold)
                            Text("${item.start}–${item.end}",style=MaterialTheme.typography.bodyMedium,color=MaterialTheme.colorScheme.primary)
                            if(item.lesson.location.isNotBlank())Text(courseLocationSpacing(item.lesson.location),style=MaterialTheme.typography.bodyMedium)
                            if (item.course.isExam) item.lesson.examSeat()?.let { Text(text.seatLabel(it), style = MaterialTheme.typography.bodyMedium) }
                            else if(course.weeks.isNotEmpty())Text(text.t("授课周：","Teaching weeks: ")+formatWeekRanges(course.weeks,if(text.isEnglish)", " else "、"),style=MaterialTheme.typography.bodySmall)
                            StatusLabels(item,text)
                        }
                    }
                }
            }
            }
        }
    }
}

@Composable
private fun TimetableBreakLabel(rest: TimetableBreak, text: UiText, modifier: Modifier) {
    val colors = MaterialTheme.colorScheme
    Column(modifier.testTag("timetable_break_${rest.kind.name.lowercase()}").semantics(mergeDescendants = true) {},
        horizontalAlignment = Alignment.CenterHorizontally, verticalArrangement = Arrangement.Center) {
        VisualCenterText(rest.kind.label(text), fontSize = 10.sp, lineHeight = 13.sp, color = colors.onSurface,
            fontWeight = FontWeight.SemiBold, maxLines = 1)
        VisualCenterText(LocalTime.ofSecondOfDay(rest.span.start * 60L).toString(),
            fontSize = 9.sp, lineHeight = 11.sp, color = colors.onSurfaceVariant, maxLines = 1)
        VisualCenterText(LocalTime.ofSecondOfDay(rest.span.end * 60L).toString(),
            fontSize = 9.sp, lineHeight = 11.sp, color = colors.onSurfaceVariant, maxLines = 1)
    }
}

private fun statusText(o:Occurrence,t:UiText)=o.statuses.joinToString(" · ") {when(it){OccurrenceStatus.OUT_OF_WEEK->t.t("非本周","Other week");OccurrenceStatus.HOLIDAY->t.t("休假 · 不上课","Holiday · no class");OccurrenceStatus.MAKEUP->t.t("调休补课","Make-up class")}}
@Composable private fun StatusLabels(o:Occurrence,t:UiText) { if(o.statuses.isNotEmpty())Text(statusText(o,t),style=MaterialTheme.typography.labelLarge,color=MaterialTheme.colorScheme.tertiary) }
