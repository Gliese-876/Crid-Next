package cn.crid.next.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.Stable
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.structuralEqualityPolicy
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.isSpecified
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.platform.LocalDensity

/** All distances in a sample are in pixels in the receiver's optical aperture. */
internal data class GlassLightSample(val position: Offset, val radius: Float, val strength: Float)
private const val SpillRadiusDp = 104f

@Stable
internal class GlassLightReceiver(private val touch: GlassTouch, private val windowRadius: Float) {
    private var coordinates: LayoutCoordinates? = null
    private var visible by mutableStateOf(Rect.Zero)
    // When a finger moves elsewhere on the screen, this value stays null and the
    // receiver can keep its existing GPU effect and its cached backdrop.
    private val nearbySource by derivedStateOf(structuralEqualityPolicy()) {
        val source = touch.motion.lightSource
        source?.takeIf {
            it !== touch && it.window === touch.window && it.lightPosition.isSpecified &&
                !visible.isEmpty && !visible.overlaps(it.lightBounds) && visible.inflate(windowRadius).contains(it.lightPosition)
        }
    }

    fun place(value: LayoutCoordinates) {
        coordinates = value
        visible = value.boundsInWindow()
    }

    fun sample(aperture: Rect, density: Float): GlassLightSample? {
        val source = nearbySource ?: return null
        val target = coordinates?.takeIf { it.isAttached } ?: return null
        if (aperture.isEmpty) return null
        val point = target.windowToLocal(source.lightPosition) - aperture.topLeft
        if (!point.isSpecified) return null
        val dx = maxOf(0f, -point.x, point.x - aperture.width)
        val dy = maxOf(0f, -point.y, point.y - aperture.height)
        val radius = SpillRadiusDp * density
        if (dx * dx + dy * dy >= radius * radius) return null
        // Distant controls never subscribe to the source's per-frame spring updates.
        val strength = source.lightStrength
        return if (strength > .001f) GlassLightSample(point, radius, strength) else null
    }
}

@Composable
internal fun rememberGlassLightReceiver(touch: GlassTouch): GlassLightReceiver {
    val density = LocalDensity.current.density
    return remember(touch, density) { GlassLightReceiver(touch, SpillRadiusDp * density) }
}
