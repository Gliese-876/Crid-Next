package cn.crid.next.ui

import android.graphics.RuntimeShader
import androidx.compose.foundation.shape.CornerBasedShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.ShaderBrush
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp

internal enum class GlassShadowProfile { Default, TabBar, Popup }
internal val GlassPopupGutter = 12.dp

@Composable
internal fun Modifier.glassShadow(
    shape: CornerBasedShape, material: GlassMaterial, appearance: GlassAppearance?,
    motion: GlassMotion, touch: GlassTouch, dark: Boolean,
    aperture: (Density.(Size, LayoutDirection) -> Rect)?, reveal: () -> Float, profile: GlassShadowProfile,
): Modifier {
    val shader = remember { RuntimeShader(ShadowShader) }
    val brush = remember(shader) { ShaderBrush(shader) }
    val tray = profile == GlassShadowProfile.TabBar
    val popup = profile == GlassShadowProfile.Popup
    val raised = profile == GlassShadowProfile.Default && (material == GlassMaterial.Regular || material == GlassMaterial.Menu)
    return drawWithCache {
        val bounds = aperture?.invoke(this, size, layoutDirection) ?: Rect(Offset.Zero, size)
        val corners = (shape.createOutline(bounds.size, layoutDirection, this) as? Outline.Rounded)?.roundRect
        val lift = (1f - .35f * touch.pressure.coerceIn(0f, 1f)) * (.35f + .65f * reveal().coerceIn(0f, 1f))
        val thicknessScale = minOf(bounds.size.minDimension, material.bevelDp.dp.toPx() / .22f) * lift
        val detail = appearance?.detail ?: 0f
        // The native tab tray has a narrow contact shadow even on a busy page.
        // The detached band in Apple's raised-toolbar demo belongs to that larger elevation.
        val tintStrength = when {
            tray -> (if (dark) .10f else .07f) + .04f * detail
            popup -> .18f + .10f * detail
            raised -> .095f + .45f * detail
            dark -> .39f
            else -> .19f
        }
        val elevation = when {
            tray -> .45.dp.toPx() * lift
            popup -> 2.dp.toPx() * lift
            raised -> .18f * thicknessScale
            else -> 1.1.dp.toPx() * lift
        }
        val tilt = if (size.minDimension > 0f) motion.tiltForDraw() else motion.tilt
        val offset = Offset(tilt.x * elevation * .75f, (1f + tilt.y * .5f) * elevation)
        val sigma = when {
            tray -> (1.35f + .45f * detail).dp.toPx() * lift
            // Leave the entire penumbra inside the transparent popup window at every tilt.
            popup -> (GlassPopupGutter.toPx() - maxOf(kotlin.math.abs(offset.x), kotlin.math.abs(offset.y))) / 3f
            raised -> .20f * thicknessScale
            else -> material.shadowDp.dp.toPx() * .58f * lift
        }.coerceAtLeast(.5f)
        val spread = if (raised) .15f * thicknessScale else 0f
        shader.setFloatUniform("center", bounds.center.x, bounds.center.y)
        shader.setFloatUniform("halfSize", bounds.width * .5f, bounds.height * .5f)
        shader.setFloatUniform("radii", corners?.topLeftCornerRadius?.x ?: 0f,
            corners?.topRightCornerRadius?.x ?: 0f, corners?.bottomLeftCornerRadius?.x ?: 0f,
            corners?.bottomRightCornerRadius?.x ?: 0f)
        shader.setFloatUniform("offset", offset.x, offset.y)
        shader.setFloatUniform("spread", spread)
        shader.setFloatUniform("sigma", sigma)
        shader.setFloatUniform("opacity", tintStrength)
        shader.setFloatUniform("transmission", if (raised) .96f - .12f * detail else 0f)
        shader.setFloatUniform("falloff", (.41f * thicknessScale).coerceAtLeast(1f))
        val region = bounds.translate(offset).inflate(spread + 3f * sigma)
        onDrawBehind { drawRect(brush, region.topLeft, region.size) }
    }
}

private const val ShadowShader = """
uniform float2 center, halfSize, offset;
uniform float4 radii;
uniform float sigma, opacity, spread, transmission, falloff;

float distanceToGlass(float2 p) {
    float r = p.y < 0.0 ? (p.x < 0.0 ? radii.x : radii.y) : (p.x < 0.0 ? radii.z : radii.w);
    float2 q = abs(p) - halfSize + r;
    return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0) - r;
}
half4 main(float2 p) {
    float2 local = p - center;
    float distance = distanceToGlass(local);
    if (distance < -1.0) return half4(0);
    float projected = distanceToGlass(local - offset) - spread;
    float coverage = 1.0 / (1.0 + exp(clamp(1.7 * projected / sigma, -9.0, 9.0)));
    coverage *= 1.0 - smoothstep(2.0, 3.0, projected / sigma);
    // Light transmitted near the rim lifts the inner edge of the penumbra.
    // In the WWDC raised-toolbar sequence its darkest band sits below this edge.
    float blocked = 1.0 - transmission * exp(-max(distance, 0.0) / falloff);
    return half4(0, 0, 0, opacity * coverage * blocked);
}
"""
