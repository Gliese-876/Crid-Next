package cn.crid.next.ui

import android.graphics.RenderEffect
import android.graphics.RuntimeShader
import android.graphics.Shader
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawWithCache
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.GraphicsLayerScope
import androidx.compose.ui.graphics.Matrix
import androidx.compose.ui.graphics.asComposeRenderEffect
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.graphics.drawscope.withTransform
import androidx.compose.ui.graphics.layer.GraphicsLayer
import androidx.compose.ui.graphics.layer.drawLayer
import androidx.compose.ui.graphics.rememberGraphicsLayer
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.kyant.backdrop.Backdrop
import kotlin.math.ceil

private val SidebarCorner = 24.dp
internal val GlassSidebarShape = RoundedCornerShape(topEnd = SidebarCorner, bottomEnd = SidebarCorner)

@Composable
internal fun rememberSidebarLight(page: GlassBackdrop, base: SolidColorBackdrop): SidebarLight {
    val field = rememberGraphicsLayer()
    return remember(page, base, field) { SidebarLight(page, base, field) }
}

/** Reflected colour from the content beside the rail. The page display list never contains
 * the sidebar, so a moving course can illuminate the glass without feeding it back into itself. */
internal class SidebarLight(
    private val page: GlassBackdrop,
    private val base: SolidColorBackdrop,
    private val field: GraphicsLayer,
) : Backdrop {
    private val shader = RuntimeShader(SpillShader)
    private val matrix = Matrix()
    private var rail by mutableStateOf<LayoutCoordinates?>(null)
    private var fieldLeft = 0f
    private var fieldSize = Size.Zero

    override val isCoordinatesDependent = true

    fun capture(modifier: Modifier): Modifier = modifier.onGloballyPositioned { rail = it }.drawWithCache {
        if (size.minDimension < 1f) return@drawWithCache onDrawBehind {}
        val ltr = layoutDirection == LayoutDirection.Ltr
        val reach = minOf(size.width * .72f, 140.dp.toPx())
        val halo = 16.dp.toPx()
        val span = reach + halo
        val height = size.height
        val columns = ceil(span / 4.dp.toPx()).toInt().coerceIn(2, 48)
        val rows = ceil(height / 7.dp.toPx()).toInt().coerceIn(2, 256)
        val cells = IntSize(columns, rows)
        val sampleWidth = 110.dp.toPx()
        val sampleLeft = if (ltr) size.width else -sampleWidth
        fieldLeft = if (ltr) size.width - reach else -halo
        fieldSize = Size(span, height)
        field.clip = true
        shader.setFloatUniform("grid", columns.toFloat(), rows.toFloat())
        shader.setFloatUniform("inward", reach / span)
        shader.setFloatUniform("rtl", if (ltr) 0f else 1f)
        shader.setFloatUniform("corner", minOf(SidebarCorner.toPx(), size.width / 2f, height / 2f))
        shader.setFloatUniform("span", span)
        shader.setFloatUniform("height", height)
        // Blur BEFORE expanding the strip. The shader reads only blended colours at each
        // height and never projects a mirrored label or a second timetable into the glass.
        val scatter = RenderEffect.createBlurEffect(columns * .16f, (rows * 15.dp.toPx() / height.coerceAtLeast(1f)).coerceAtLeast(.5f),
            Shader.TileMode.CLAMP)
        field.renderEffect = RenderEffect.createChainEffect(RenderEffect.createRuntimeShaderEffect(shader, "page"), scatter)
            .asComposeRenderEffect()
        onDrawBehind {
            val receiver = rail?.takeIf { it.isAttached } ?: return@onDrawBehind
            field.record(cells) {
                drawRect(base.color)
                scale(columns / sampleWidth, rows / height.coerceAtLeast(1f), Offset.Zero) {
                    translate(left = -sampleLeft) {
                        with(page) { drawBackdrop(this@onDrawBehind, receiver, null) }
                    }
                }
            }
            // The rail's opaque optical pass covers this inside the outline. Outside,
            // the same colours mix into the cast shadow on the adjoining page.
            drawField()
        }
    }

    private fun DrawScope.drawField() {
        if (field.size.width <= 0 || field.size.height <= 0) return
        translate(left = fieldLeft) {
            scale(fieldSize.width / field.size.width, fieldSize.height / field.size.height, Offset.Zero) { drawLayer(field) }
        }
    }

    override fun DrawScope.drawBackdrop(density: Density, coordinates: LayoutCoordinates?, layerBlock: (GraphicsLayerScope.() -> Unit)?) {
        with(base) { drawBackdrop(density, coordinates, layerBlock) }
        val source = rail?.takeIf { it.isAttached } ?: return
        val target = coordinates?.takeIf { it.isAttached } ?: return
        matrix.reset()
        target.transformFrom(source, matrix)
        withTransform({ transform(matrix) }) { drawField() }
    }
}

private const val SpillShader = """
uniform shader page;
uniform float2 grid;
uniform float inward, rtl, corner, span, height;
half4 main(float2 p) {
    float x = mix(p.x / grid.x, 1.0 - p.x / grid.x, rtl);
    // Most weight falls beyond the narrow page margin and timetable's time column.
    float3 c = page.eval(float2(grid.x * mix(.24, .76, rtl), p.y)).rgb * .16
             + page.eval(float2(grid.x * mix(.52, .48, rtl), p.y)).rgb * .36
             + page.eval(float2(grid.x * mix(.78, .22, rtl), p.y)).rgb * .48;
    float saturation = max(c.r, max(c.g, c.b)) - min(c.r, min(c.g, c.b));
    float y = p.y * height / grid.y;
    float dy = max(corner - min(y, height - y), 0.0);
    float curvedInset = corner - sqrt(max(corner * corner - dy * dy, 0.0));
    float distance = inward - x - curvedInset / span;
    float inside = clamp(1.0 - distance / inward, 0.0, 1.0);
    float outside = clamp(1.0 + distance / (1.0 - inward), 0.0, 1.0);
    float strength = distance >= 0.0 ? .83 * inside * inside * inside : .30 * outside * outside;
    float alpha = strength * smoothstep(.025, .16, saturation) * smoothstep(0.0, corner * .55, min(y, height-y));
    return half4(c * alpha, alpha);
}
"""
