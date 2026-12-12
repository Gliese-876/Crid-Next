package cn.crid.next.ui

import android.graphics.BlendMode
import android.graphics.RenderEffect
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
    val broadBlur = remember { GlassBlur() }
    val fineBlur = remember { GlassBlur() }
    return drawPlainBackdrop(backdrop = scene, shape = { RectangleShape }, effects = {
        val darkness = appearance.darkness
        if (size.isSpecified && size.height > 0f) {
            val radius = minOf(12.dp.toPx(), size.height * .15f)
            padding = ceil(3f * radius)
            // Blend two continuous native blurs over the original page. Spacing individual
            // texture taps far apart repeats the strokes of small, high-contrast type.
            fun band(name: String, blur: RenderEffect, start: Float, end: Float): RenderEffect {
                val mask = obtainRuntimeShader(name, ScrollEdgeMask)
                mask.setFloatUniform("top", padding)
                mask.setFloatUniform("height", size.height)
                mask.setFloatUniform("fade", start, end)
                return RenderEffect.createChainEffect(RenderEffect.createRuntimeShaderEffect(mask, "scene"), blur)
            }
            val fine = band("CridEdgeFine", fineBlur.at(radius * .28f), .57f, 1f)
            val broad = band("CridEdgeBroad", broadBlur.at(radius), .20f, .86f)
            val blurred = RenderEffect.createBlendModeEffect(fine, broad, BlendMode.SRC_OVER)
            val veil = obtainRuntimeShader("CridEdgeVeil", ScrollEdgeVeil)
            val lightPaper = if (windowDark) Color(0xFFF9F9F9) else pageColor
            val darkPaper = if (windowDark) pageColor else Color.Black
            val paper = lerp(lightPaper, darkPaper, darkness)
            veil.setFloatUniform("paper", paper.red, paper.green, paper.blue)
            veil.setFloatUniform("strength", .80f + (.23f - .80f) * darkness)
            veil.setFloatUniform("top", padding)
            veil.setFloatUniform("height", size.height)
            renderEffect = RenderEffect.createChainEffect(RenderEffect.createRuntimeShaderEffect(veil, "scene"), blurred)
        }
    })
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
    float veil = strength * (1.0 - smoothstep(.12, .92, (p.y - top) / height));
    return half4(mix(color.rgb, paper * color.a, veil), color.a);
}
"""
