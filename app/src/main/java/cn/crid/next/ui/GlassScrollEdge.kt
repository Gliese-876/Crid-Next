package cn.crid.next.ui

import android.graphics.BlendMode
import android.graphics.RenderEffect
import android.graphics.RuntimeShader
import android.graphics.Shader
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.isSpecified
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.unit.dp
import com.kyant.backdrop.Backdrop
import com.kyant.backdrop.drawPlainBackdrop
import kotlin.math.ceil

@Composable
internal fun Modifier.softScrollEdge(scene: Backdrop, appearance: GlassAppearance, windowDark: Boolean,
    pageColor: Color): Modifier {
    if (scene is SolidColorBackdrop) return this
    val edge = remember { ScrollEdgeBlur() }
    val contrast = LocalGlassContrast.current
    return drawPlainBackdrop(backdrop = scene, shape = { RectangleShape }, effects = {
        val darkness = appearance.surfaceDarkness(contrast)
        if (size.isSpecified && size.height > 0f) {
            val radius = minOf(12.dp.toPx(), size.height * .15f)
            padding = ceil(3f * radius)
            val blurred = edge.at(size.height, radius, padding)
            val veil = obtainRuntimeShader("CridEdgeVeil", ScrollEdgeVeil)
            val lightPaper = if (windowDark) Color(0xFFF9F9F9) else pageColor
            val darkPaper = if (windowDark) pageColor else Color.Black
            val paper = lerp(lightPaper, darkPaper, darkness)
            veil.setFloatUniform("paper", paper.red, paper.green, paper.blue)
            val strength = .85f - .33f * darkness
            veil.setFloatUniform("strength", strength + (.96f - strength) * contrast)
            veil.setFloatUniform("top", padding)
            veil.setFloatUniform("height", size.height)
            renderEffect = RenderEffect.createChainEffect(RenderEffect.createRuntimeShaderEffect(veil, "scene"), blurred)
        }
    })
}

/** Only the veil changes as the toolbar switches ink. Reuse the two native
 * blur passes and their masks until the header size or display density changes. */
private class ScrollEdgeBlur {
    private var lastHeight = 0f
    private var lastRadius = 0f
    private var cached: RenderEffect? = null

    fun at(height: Float, radius: Float, padding: Float): RenderEffect {
        if (height == lastHeight && radius == lastRadius) cached?.let { return it }
        fun band(spread: Float, start: Float, end: Float): RenderEffect {
            val mask = RuntimeShader(ScrollEdgeMask)
            mask.setFloatUniform("top", padding)
            mask.setFloatUniform("height", height)
            mask.setFloatUniform("fade", start, end)
            val blur = RenderEffect.createBlurEffect(spread, spread, Shader.TileMode.CLAMP)
            return RenderEffect.createChainEffect(RenderEffect.createRuntimeShaderEffect(mask, "scene"), blur)
        }
        val fine = band(radius * .28f, .57f, 1f)
        val broad = band(radius, .20f, .86f)
        lastHeight = height
        lastRadius = radius
        return RenderEffect.createBlendModeEffect(fine, broad, BlendMode.SRC_OVER).also { cached = it }
    }
}

private const val ScrollEdgeMask = """
uniform shader scene;
uniform float2 fade;
uniform float top, height;
half4 main(float2 p) {
    float y = (p.y - top) / height;
    return scene.eval(p) * (1.0 - smoothstep(fade.x, fade.y, y));
}
"""

private const val ScrollEdgeVeil = """
uniform shader scene;
uniform float3 paper;
uniform float strength, top, height;
half4 main(float2 p) {
    half4 color = scene.eval(p);
    float veil = strength * (1.0 - smoothstep(.48, .96, (p.y - top) / height));
    return half4(mix(color.rgb, paper * color.a, veil), color.a);
}
"""
