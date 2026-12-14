package cn.crid.next.ui

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.ScrollState
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.nestedscroll.NestedScrollConnection
import androidx.compose.ui.input.nestedscroll.NestedScrollSource
import androidx.compose.ui.layout.SubcomposeLayout
import androidx.compose.ui.unit.Constraints
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.offset
import com.kyant.backdrop.backdrops.rememberCombinedBackdrop
import kotlin.math.abs

internal val LocalFloatingToolbarPadding = staticCompositionLocalOf { 0.dp }
private val LocalPageListState = staticCompositionLocalOf<LazyListState?> { null }
internal val LocalPageChromeAppearance = staticCompositionLocalOf<GlassAppearance?> { null }

@Composable
internal fun pageListState(): LazyListState = LocalPageListState.current ?: rememberLazyListState()

/** A reversal must travel a little before the tab bar changes size. Ignore flings and pager drags. */
internal class GlassBarScroll(private val threshold: Float) : NestedScrollConnection {
    var minimized by mutableStateOf(false)
        private set
    private var travel = 0f

    fun expand() {
        minimized = false
        travel = 0f
    }

    override fun onPostScroll(consumed: Offset, available: Offset, source: NestedScrollSource): Offset {
        if (source != NestedScrollSource.UserInput || abs(consumed.y) <= abs(consumed.x)) return Offset.Zero
        if (travel * consumed.y < 0f) travel = 0f
        travel = (travel + consumed.y).coerceIn(-threshold, threshold)
        if (travel <= -threshold) minimized = true
        if (travel >= threshold * .5f) minimized = false
        return Offset.Zero
    }
}

/** The header samples the list below it. Its own buttons never enter that sampling layer. */
@Composable
internal fun PageChrome(
    modifier: Modifier, underlap: Boolean, scrollingColumn: ScrollState? = null,
    header: @Composable () -> Unit, content: @Composable () -> Unit,
) {
    val background = LocalGlassBackground.current
    if (!underlap) {
        Column(modifier) {
            header()
            Box(Modifier.weight(1f)) { content() }
        }
        return
    }
    val listState = if (scrollingColumn == null) rememberLazyListState() else null
    val list = if (background != null) rememberGlassBackdrop(crossWindow = false) else null
    val scene = if (background != null && list != null) rememberCombinedBackdrop(background, list) else null
    // At the start of the list its top padding leaves the header looking at the
    // plain page. Attach the effect only after content actually moves beneath it.
    val underHeader by remember(listState, scrollingColumn) {
        derivedStateOf { scrollingColumn?.canScrollBackward ?: (listState?.canScrollBackward == true) }
    }
    val softened = if (underHeader && scene != null) rememberGlassBackdrop(crossWindow = false) else null
    val opticalScene = if (softened != null && scene != null) rememberCombinedBackdrop(scene, softened) else background
    val windowDark = LocalLiquidGlassDark.current ?: false
    // A dark photo must be able to reverse the header's lighting even while the
    // old light scroll edge is still fading. Measure the unprocessed page.
    val appearance = if (background != null)
        rememberGlassAppearance(if (underHeader) scene else background, windowDark) else null
    val pageColor = (background as? SolidColorBackdrop)?.color ?: MaterialTheme.colorScheme.background
    SubcomposeLayout(modifier) { constraints ->
        val bar = subcompose("toolbar") {
            val ink = if (appearance != null) rememberGlassInk(appearance, windowDark, MaterialTheme.colorScheme).value.onSurface
                else LocalContentColor.current
            CompositionLocalProvider(LocalGlassBackground provides opticalScene,
                LocalPageChromeAppearance provides appearance, LocalContentColor provides ink) {
                Box { header() }
            }
        }.single().measure(constraints.copy(minHeight = 0))
        // Keep the same composition slot when glass is toggled. Drafts, focused
        // controls and the list itself survive as the header moves over the page.
        val reserved = if (background == null) bar.height else 0
        val page = subcompose("page") {
            CompositionLocalProvider(LocalFloatingToolbarPadding provides (bar.height - reserved).toDp(),
                LocalPageListState provides listState) {
                Box(list?.capture(Modifier.fillMaxSize()) ?: Modifier.fillMaxSize()) { content() }
            }
        }.single().measure(constraints.offset(vertical = -reserved))
        val edge = if (softened != null && scene != null && appearance != null) subcompose("scroll edge") {
            Box(softened.capture(Modifier.fillMaxSize()).graphicsLayer {
                val distance = scrollingColumn?.value ?: listState?.let {
                    if (it.firstVisibleItemIndex == 0) it.firstVisibleItemScrollOffset else Int.MAX_VALUE
                } ?: 0
                val t = (distance / 24.dp.toPx()).coerceIn(0f, 1f)
                alpha = t * t * (3f - 2f * t)
            }.softScrollEdge(scene, appearance, windowDark, pageColor))
        }.single().measure(Constraints.fixed(page.width, minOf(page.height, bar.height + 24.dp.roundToPx()))) else null
        layout(page.width, page.height + reserved) {
            page.place(0, reserved)
            edge?.place(0, 0)
            bar.place(0, 0)
        }
    }
}
