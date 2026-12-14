package cn.crid.next.ui

import android.view.View
import androidx.compose.runtime.Stable
import androidx.compose.runtime.State
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.LayoutDirection
import kotlin.math.roundToInt

// The toolbar contracts to a small lens before the menu expands from that same contour.
private const val Handoff = .26f
private fun smooth(value: Float): Float {
    val t = value.coerceIn(0f, 1f)
    return t * t * (3f - 2f * t)
}

@Stable
internal class GlassMenuSource {
    var progress by mutableStateOf<State<Float>?>(null)
        private set
    var popupCommitted by mutableStateOf(false)
        private set
    private var pendingOwner: Boolean? = null
    private var group: LayoutCoordinates? = null
    private var trigger: LayoutCoordinates? = null

    fun trackTrigger(modifier: Modifier) = modifier.onGloballyPositioned { trigger = it }
    fun bind(animation: State<Float>?) {
        progress = animation
        pendingOwner = null
        popupCommitted = false
    }

    fun trackGroup(modifier: Modifier, view: View) = modifier.onGloballyPositioned { group = it }.drawWithContent {
        val beforeHandoff = (progress?.value ?: 0f) < Handoff
        if (beforeHandoff || !popupCommitted) {
            drawContent()
            if (beforeHandoff && popupCommitted) confirmAfterDraw(view, popup = false)
        }
    }

    fun drawPopup(modifier: Modifier, view: View) = modifier.drawWithContent {
        val pastHandoff = menuVisible(progress?.value ?: 0f)
        if (pastHandoff || popupCommitted) {
            drawContent()
            if (pastHandoff && !popupCommitted) confirmAfterDraw(view, popup = true)
        }
    }

    // A popup and its Activity submit independently. Keep the same seed covered until
    // the receiving renderer has actually submitted its frame, including on return.
    private fun confirmAfterDraw(view: View, popup: Boolean) {
        if (pendingOwner == popup) return
        val animation = progress ?: return
        pendingOwner = popup
        view.viewTreeObserver.registerFrameCommitCallback {
            view.post {
                if (progress === animation && pendingOwner == popup) {
                    pendingOwner = null
                    if (menuVisible(animation.value) == popup) popupCommitted = popup
                }
            }
        }
        view.postInvalidateOnAnimation()
    }

    private fun tapCenter(size: Size): Offset {
        val receiver = group?.takeIf { it.isAttached }
        val button = trigger?.takeIf { it.isAttached }
        if (receiver == null || button == null) return Offset(size.width * .5f, size.height * .5f)
        return receiver.localPositionOf(button, Offset(button.size.width * .5f, button.size.height * .5f))
    }

    fun seedSize(fallback: Float): Size {
        val groupSize = group?.takeIf { it.isAttached }?.size
        val height = minOf(groupSize?.height?.toFloat() ?: fallback,
            trigger?.takeIf { it.isAttached }?.size?.height?.toFloat() ?: fallback)
        val width = groupSize?.width?.toFloat() ?: height
        val tap = tapCenter(Size(width, height))
        val available = 2f * minOf(tap.x, width - tap.x).coerceAtLeast(1f)
        return Size(minOf(height * 1.24f, available), height * .96f)
    }

    fun groupBounds(anchor: IntRect): IntRect {
        val size = group?.takeIf { it.isAttached }?.size ?: return anchor
        val tap = tapCenter(Size(size.width.toFloat(), size.height.toFloat()))
        val x = (anchor.center.x - tap.x).roundToInt()
        val y = (anchor.center.y - tap.y).roundToInt()
        return IntRect(x, y, x + size.width, y + size.height)
    }

    internal val sourceAperture: Density.(Size, LayoutDirection) -> Rect = { size, _ -> sourceRect(size) }

    private fun sourceRect(size: Size): Rect {
        val contraction = smooth((progress?.value ?: 0f) / Handoff)
        val center = tapCenter(size)
        val seed = seedSize(size.height)
        val x = (center.x - seed.width * .5f) * contraction
        val y = (center.y - seed.height * .5f) * contraction
        return Rect(x, y, x + size.width + (seed.width - size.width) * contraction,
            y + size.height + (seed.height - size.height) * contraction)
    }

    // Apply this to the drawing, not the coordinates that Android uses to position the popup.
    fun contractGlyphs() = Modifier.graphicsLayer {
        alpha = 1f - smooth((progress?.value ?: 0f) / Handoff * 1.4f)
    }.drawWithContent {
        val rect = sourceRect(size)
        if (size.minDimension > 0f) translate(rect.left, rect.top) {
            scale(rect.width / size.width, rect.height / size.height, Offset.Zero) {
                this@drawWithContent.drawContent()
            }
        }
    }

    fun menuGrowth(value: Float): Float = smooth((value - Handoff) / (1f - Handoff))
    fun menuVisible(value: Float): Boolean = value >= Handoff
}
