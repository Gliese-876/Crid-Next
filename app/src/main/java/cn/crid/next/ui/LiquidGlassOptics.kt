package cn.crid.next.ui

import android.graphics.RenderEffect
import android.graphics.Shader
import androidx.compose.foundation.shape.CornerBasedShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.isSpecified
import androidx.compose.ui.graphics.Outline
import androidx.compose.ui.graphics.RectangleShape
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.unit.Density
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import com.kyant.backdrop.Backdrop
import com.kyant.backdrop.BackdropEffectScope
import com.kyant.backdrop.drawBackdrop
import kotlin.math.ceil

internal enum class GlassMaterial(
    val scatteringDp: Float,
    val lightTint: Float,
    val bevelDp: Float,
    val shadowDp: Float,
    val darkTint: Float = lightTint,
) {
    Regular(6f, .22f, 18f, 9f, darkTint = .21f),
    Clear(2.5f, 0f, 12f, 9f),
    Selection(.8f, 0f, 6f, 3f),
    InteractiveSelection(.18f, 0f, 6f, 3f),
    Menu(8.5f, .29f, 15f, 15f, darkTint = .34f),
}

@Composable
internal fun Modifier.liquidGlassSurface(
    backdrop: Backdrop,
    shape: CornerBasedShape,
    dark: Boolean,
    material: GlassMaterial = GlassMaterial.Regular,
    touch: GlassTouch = rememberGlassTouch(),
    observeTouch: Boolean = true,
    appearance: GlassAppearance? = null,
    aperture: (Density.(Size, LayoutDirection) -> Rect)? = null,
    shadowProfile: GlassShadowProfile = GlassShadowProfile.Default,
    reveal: () -> Float = { 1f },
): Modifier {
    val motion = LocalGlassMotion.current
    val contrast = LocalGlassContrast.current.coerceIn(0f, 1f)
    // A lifted selection magnifies the label already painted on the tray.
    // Tinting that second pass would wash the label out during a drag.
    val carriesText = material == GlassMaterial.Regular || material == GlassMaterial.Menu
    val tint = if (carriesText) LocalGlassTintAmount.current.coerceIn(0f, 1f) else 0f
    val tabLens = material == GlassMaterial.Selection || material == GlassMaterial.InteractiveSelection
    // Blurring a uniform page color gives the identical color at every sample.
    val scatter = if (backdrop is SolidColorBackdrop) null else remember { GlassBlur() }
    val solidPaper = (backdrop as? SolidColorBackdrop)?.takeIf { it.color.alpha == 1f }?.argb
    val tracked = if (appearance != null && carriesText) {
        observeGlassScene(appearance.source ?: backdrop, appearance, shape, aperture)
    } else this
    val receiver = if (material == GlassMaterial.Regular || material == GlassMaterial.Clear) rememberGlassLightReceiver(touch) else null
    val receiverFrame = if (receiver != null) tracked.onGloballyPositioned(receiver::place) else tracked
    val surface = if (observeTouch) receiverFrame.glassTouch(touch) else receiverFrame
    return surface.glassShadow(shape, material, appearance, motion, touch, dark, aperture, reveal, shadowProfile).drawBackdrop(
        backdrop = backdrop,
        shape = { if (aperture == null) shape else RectangleShape },
        effects = {
            // Read motion in the effect observer. A sensor update should only update the
            // layer's uniforms, even when the observer first attaches before measurement.
            val measured = size.isSpecified && size.minDimension > 0f
            val tilt = if (measured) motion.tiltForDraw() else motion.tilt
            val pull = touch.pull
            val pressure = touch.pressure
            val growth = reveal().coerceIn(0f, 1f)
            val darkness = appearance?.surfaceDarkness(contrast) ?: if (dark) 1f else 0f
            val restTone = material.lightTint + (material.darkTint - material.lightTint) * darkness
            // The midpoint retains the former Tinted appearance.
            val tone = restTone + (1f - restTone) * .72f * tint
            val diffusion = if (carriesText) appearance?.diffusionLevel ?: 0 else 0
            val contact = if (tabLens && !observeTouch) Offset(.5f, .5f) else touch.position
            // Observe aperture motion on attachment as well. Layout may be unchanged
            // while the visible edge of a dragged native sheet moves.
            val bounds = aperture?.invoke(this, if (measured) size else Size.Zero, layoutDirection)
            val neighbour = receiver?.sample(bounds ?: if (measured) Rect(Offset.Zero, size) else Rect.Zero, this.density)
            if (measured) {
                traceGlass(shape, scatter, solidPaper, darkness, material, contrast, tone, diffusion, tilt, contact,
                    pressure, pull, growth, bounds, neighbour)
            }
        },
        highlight = null,
        shadow = null,
    )
}

/** Keep the three kernel sizes for this surface across scroll and lighting updates. */
private class GlassBlur {
    private var baseRadius = -1f
    private val kernels = arrayOfNulls<RenderEffect>(3)

    fun at(radius: Float, level: Int): RenderEffect {
        if (baseRadius != radius) {
            kernels.fill(null)
            baseRadius = radius
        }
        kernels[level]?.let { return it }
        val spread = radius * (1f + level * .18f)
        return RenderEffect.createBlurEffect(spread, spread, Shader.TileMode.CLAMP).also { kernels[level] = it }
    }
}

private fun BackdropEffectScope.traceGlass(
    shape: CornerBasedShape,
    blur: GlassBlur?,
    solidPaper: Int?,
    darkness: Float,
    material: GlassMaterial,
    contrast: Float,
    tone: Float,
    diffusion: Int,
    tilt: Offset,
    contact: Offset,
    pressure: Float,
    pull: Offset,
    growth: Float,
    aperture: Rect?,
    neighbour: GlassLightSample?,
) {
    val extent = aperture?.size ?: size
    val outline = shape.createOutline(extent, layoutDirection, this)
    val corners = (outline as? Outline.Rounded)?.roundRect
    val fullBevel = minOf(extent.minDimension * .22f, material.bevelDp.dp.toPx())
    val bevel = maxOf(.25f, fullBevel * growth)
    // A compact lens can have broad shoulders without being equally thick in depth.
    val axialDepth = if (material == GlassMaterial.Clear) {
        minOf(bevel, (extent.minDimension * .15f * growth).coerceAtLeast(.25f))
    } else bevel
    // Transmitted rays bend inward. Only reflection can reach 2.5 bevel widths outside.
    // Keep the backing texture dimensions fixed while the aperture changes in screen space.
    val sampleMargin = if (aperture == null) bevel else minOf(size.minDimension * .22f, material.bevelDp.dp.toPx())
    // An aperture animates inside a fixed-size backing. Its full measured bounds
    // keep the blur kernel and its sample margin stable until the layout settles.
    val maxRadius = material.scatteringDp.dp.toPx()
    val radius = if (material == GlassMaterial.Regular) minOf(maxRadius, size.minDimension * .058f) else maxRadius
    val scatter = blur?.at(radius, diffusion)
    // Keep the texture dimensions stable as the kernel changes. Three base
    // radii cover the widest kernel's visible falloff beyond the reflected rays.
    val blurMargin = if (scatter == null) 0f else 3f * radius
    // A toolbar over bare paper has the same colour at every ray endpoint. It
    // needs its real contour and highlights, but no padded offscreen texture.
    padding = if (solidPaper != null) 0f else ceil(sampleMargin * (if (material == GlassMaterial.Regular) 1.5f else 2.5f) + blurMargin)
    val shader = obtainRuntimeShader("CridGlassOptics", GlassOpticalShader)
    shader.setColorUniform("solidPaper", solidPaper ?: android.graphics.Color.TRANSPARENT)
    shader.setFloatUniform("extent", extent.width, extent.height)
    shader.setFloatUniform("origin", aperture?.left ?: 0f, aperture?.top ?: 0f)
    shader.setFloatUniform("maskAperture", if (aperture == null) 0f else 1f)
    shader.setFloatUniform("pad", padding)
    shader.setFloatUniform("radii", corners?.topLeftCornerRadius?.x ?: 0f,
        corners?.topRightCornerRadius?.x ?: 0f, corners?.bottomLeftCornerRadius?.x ?: 0f,
        corners?.bottomRightCornerRadius?.x ?: 0f)
    shader.setFloatUniform("bevel", bevel)
    shader.setFloatUniform("axialDepth", axialDepth)
    shader.setFloatUniform("pixel", density)
    shader.setFloatUniform("tilt", tilt.x, tilt.y)
    shader.setFloatUniform("finger", contact.x * extent.width, contact.y * extent.height)
    shader.setFloatUniform("pressure", pressure.coerceIn(-.15f, 1.15f))
    shader.setFloatUniform("nearLight", neighbour?.position?.x ?: 0f, neighbour?.position?.y ?: 0f,
        neighbour?.radius ?: 1f, neighbour?.strength ?: 0f)
    shader.setFloatUniform("pull", pull.x, pull.y)
    shader.setFloatUniform("dark", darkness)
    shader.setFloatUniform("selected", if (material == GlassMaterial.Selection) 1f else 0f)
    shader.setFloatUniform("focus", if (material == GlassMaterial.InteractiveSelection) 1f else 0f)
    shader.setFloatUniform("tone", maxOf(tone, contrast * .86f))
    // A clear lens transmits detail on a bright scene even in a dark window.
    // The stronger luminance adaptation belongs to text-carrying regular glass.
    val adaptation = when (material) {
        GlassMaterial.Regular -> 0f
        GlassMaterial.Clear, GlassMaterial.InteractiveSelection -> .22f
        else -> 1f
    }
    shader.setFloatUniform("regular", if (material == GlassMaterial.Regular) 1f else 0f)
    shader.setFloatUniform("menu", if (material == GlassMaterial.Menu) 1f else 0f)
    shader.setFloatUniform("adaptation", adaptation)
    shader.setFloatUniform("contrast", contrast)
    shader.setFloatUniform("growth", growth)
    val lens = RenderEffect.createRuntimeShaderEffect(shader, "scene")
    renderEffect = if (scatter == null) lens else RenderEffect.createChainEffect(lens, scatter)
}

// All lengths in the ray calculation are screen pixels. The front shoulders have a
// circular cross section, the rear face is flat, and the captured page lies below it.
private const val GlassOpticalShader = """
uniform shader scene;
layout(color) uniform half4 solidPaper;
uniform float2 extent, tilt, finger, pull, origin;
uniform float4 radii;
uniform float4 nearLight;
uniform float pad, bevel, axialDepth, pixel, pressure, dark, selected, tone, contrast, growth, focus, maskAperture, adaptation, regular, menu;

float3 backdrop(float2 p, float2 anchor) {
    if (solidPaper.a > .5) return solidPaper.rgb;
    float4 sampleColor = scene.eval(p);
    // A reflected ray can leave the part of the padded layer that Android
    // rasterized. Extend the local colour into that gap without applying a
    // second coat of colour to an already translucent source.
    if (sampleColor.a < 1.0) {
        float4 localColor = scene.eval(anchor);
        if (localColor.a > sampleColor.a) {
            sampleColor.rgb += localColor.rgb * (1.0 - sampleColor.a / localColor.a);
            sampleColor.a = localColor.a;
        }
    }
    float3 base = float3(mix(.96, .086, dark));
    return sampleColor.rgb + base * (1.0 - sampleColor.a);
}

// Entry at the curved front, intersection with the back, and exit onto the page.
// The third component is reflected energy at the back, including total reflection.
float3 traceRay(float3 n, float index, float height, float gap) {
    float3 inside = refract(float3(0, 0, -1), n, 1.0 / index);
    float2 atBack = inside.xy * (height / -inside.z);
    float3 leaving = refract(inside, float3(0, 0, 1), index);
    float cosOut = -leaving.z;
    // Near grazing incidence the intersection leaves our finite screen-space scene.
    float2 offset = atBack + leaving.xy * (gap / max(cosOut, .12));
    offset *= min(1.0, (bevel * 4.0) / max(length(offset), .01));
    float backReflection = cosOut <= 0.0 ? 1.0 : .04 + .96 * pow(1.0 - cosOut, 5.0);
    return float3(offset, backReflection);
}

half4 main(float2 p) {
    float2 local = p - pad - origin;
    // The input includes a margin for rays and blur. The output is clipped to
    // the outline after this effect; keep a two-pixel guard for antialiasing.
    if (any(lessThan(local, float2(-2.0))) || any(greaterThan(local, extent + 2.0))) {
        return half4(0);
    }
    float2 center = local - extent * .5;
    float corner = center.y < 0.0
        ? (center.x < 0.0 ? radii.x : radii.y)
        : (center.x < 0.0 ? radii.z : radii.w);
    float2 q = abs(center) - extent * .5 + corner;
    float2 arc = max(q, 0.0);
    float arcLength = length(arc);
    float depth = corner - arcLength - min(max(q.x, q.y), 0.0);
    if (depth < -2.0) {
        return half4(0);
    }
    float2 outward = arcLength > .001 ? arc / arcLength
        : (q.x > q.y ? float2(1, 0) : float2(0, 1));
    outward *= sign(center);

    // Regular glass has a shallower optical shoulder. At grazing angles its
    // scattering layer transmits less light along a single, sharply bent ray.
    float shoulder = clamp(1.0 - max(depth, 0.0) / bevel, 0.0, 1.0) * growth * mix(1.0, .92, regular);
    float nz = sqrt(max(.001, 1.0 - shoulder * shoulder));
    float reach = clamp(min(extent.x, extent.y) * .62, 16.0 * pixel, 60.0 * pixel);
    float2 fromTouch = (local - finger) / reach;
    float contact = pressure == 0.0 ? 0.0 : exp(-dot(fromTouch, fromTouch) * 1.7) * pressure;
    // The movable selection lifts into a convex lens on press. A deep central
    // dimple would counteract its magnification exactly where the finger rests.
    float dimple = mix(.40, .04, focus);
    float2 slope = tilt * .035 + pull * .12 - fromTouch * (dimple * contact);
    // A shallow axial profile makes an elliptical bevel. Differentiate that
    // surface for the normal and use its equal-area radius for the scene gap.
    float3 n = normalize(float3(outward * (shoulder * (axialDepth / bevel)) + slope * nz, nz));
    float height = axialDepth * (.20 + nz) * (1.0 - .23 * contact);
    float gap = (axialDepth < bevel ? sqrt(bevel * axialDepth) : axialDepth) * mix(3.25 - .42 * pressure, 1.55 - .20 * pressure, regular);

    // The travelling selection focuses its icon and label through the flat
    // center. Let that magnification meet the curved side continuously.
    float2 samplePoint = p - (.123 * focus * (1.0 - shoulder)) * center;
    float3 green = traceRay(n, 1.50, height, gap);
    float3 transmitted = backdrop(samplePoint + green.xy, p);
    if (shoulder > .04 && solidPaper.a < .5) {
        float3 red = traceRay(n, 1.485, height, gap);
        float3 blue = traceRay(n, 1.517, height, gap);
        transmitted.r = backdrop(samplePoint + red.xy, p).r;
        transmitted.b = backdrop(samplePoint + blue.xy, p).b;
    }
    // Adapt the body to the sampled luminance so foreground glyphs retain contrast.
    float luminance = dot(transmitted, float3(.2126, .7152, .0722));
    float3 tint = float3(mix(.98, mix(.085, .216, regular), dark));
    float scrim = mix(.030 + .63 * adaptation * (1.0 - smoothstep(.10, .50, luminance)),
                      .045 + .66 * adaptation * smoothstep(.29, .82, luminance), dark);
    float3 body = mix(transmitted, tint, scrim);
    body += (1.0 - dark) * (.022 + .085 * transmitted) * clamp(1.0 - luminance, 0.0, .60);
    float3 selection = float3(mix(1.0, .88, dark));
    body = mix(body, selection, selected * mix(.38, .17, dark));
    body = mix(body, transmitted, focus);
    // Keep a toolbar legible while its ink adapts to a crossing black/white boundary.
    // On a matching background the centre transmits the colours of the page.
    float opposite = mix(1.0 - smoothstep(.08, .49, luminance), smoothstep(.51, .92, luminance), dark);
    float inkProtection = regular * opposite * mix(.575, .38, dark);
    body = mix(body, tint, max(tone, inkProtection));
    // Light menus over artwork lift saturated midtones behind their dark labels.
    // A screen blend retains the page hue without adding another opaque white layer.
    if (menu > .5 && dark < 1.0) {
        float chroma = max(max(transmitted.r, transmitted.g), transmitted.b) - min(min(transmitted.r, transmitted.g), transmitted.b);
        float lift = (1.0 - dark) * (1.0 - contrast) * smoothstep(.08, .48, chroma)
            * (1.0 - smoothstep(.42, .66, luminance));
        body += .86 * lift * body * max(1.0 - body, 0.0);
    }

    float3 reflected = reflect(float3(0, 0, -1), n);
    float2 lightXY = float2(-.94, .34) - tilt * 1.35 + pull * .28;
    float3 key = normalize(float3(lightXY, .70));
    float3 fill = normalize(float3(-lightXY, .34));
    float keyLight = pow(max(dot(reflected, key), 0.0), 12.0);
    float fillLight = pow(max(dot(reflected, fill), 0.0), 18.0);
    float3 sky = float3(mix(.76, .38, dark));
    float3 environment = mix(sky, transmitted, .52) + (.32 * keyLight + .29 * fillLight);
    if (reflected.z < 0.0) {
        float2 planeHit = reflected.xy * min(bevel * mix(2.5, 1.5, regular), (height + gap) / max(.08, -reflected.z));
        environment = mix(environment, backdrop(p + planeHit, p), min(-reflected.z, .80));
    }
    float fresnel = .04 + .96 * pow(1.0 - n.z, 5.0);
    float reflection = fresnel + (1.0 - fresnel) * green.z;
    reflection *= 1.0 - .72 * regular * shoulder;
    float3 result = mix(body, environment, reflection);
    float rim = (1.0 - smoothstep(.16 * pixel, 1.05 * pixel, max(depth, 0.0))) * growth;
    float2 axis = lightXY / max(length(lightXY), .001);
    float keyFacing = dot(outward, axis);
    float fillFacing = dot(outward, -axis + .065 * float2(-axis.y, axis.x));
    float edgeLight = 1.12 * pow(max(keyFacing, 0.0), 7.5) + .99 * pow(max(fillFacing, 0.0), 20.0);
    // A narrow dark return just inside the highlight keeps the contour
    // distinct even on white paper. Leave clear magnifying lenses unchanged.
    float chrome = regular + menu;
    float innerEdge = 4.0 * rim * (1.0 - rim);
    result *= 1.0 - .20 * rim * (1.0 - edgeLight) * mix(1.0, .44, regular)
        - .085 * chrome * innerEdge;
    float halo = .32 * growth * exp(-max(depth, 0.0) / (2.0 * pixel));
    float3 glint = float3(mix(.98, .88, max(-keyFacing, 0.0)));
    float specular = min(1.0, rim * mix(1.0, .57, regular) + halo * mix(1.0, .20, regular)) * edgeLight;
    float scatteredLight = .13 * regular * rim * mix(1.0, luminance, dark);
    result += (glint - result) * min(1.0, specular + scatteredLight + .13 * menu * halo * edgeLight);
    // A face-up surface still catches the fixed environment light. The first
    // pose reading steers and strengthens that reflection on the same shoulder.
    float shoulderLight = regular * mix(.25, 1.0, min(length(tilt), 1.0)) * smoothstep(-.25, .75, keyFacing);
    result += (1.0 - result) * (.18 * shoulderLight * exp(-max(depth, 0.0) / (3.2 * pixel)));
    result += (1.0 - result) * (.16 * max(contact, 0.0));
    if (nearLight.w > 0.0) {
        float2 separation = (local - nearLight.xy) / max(nearLight.z, 1.0);
        float falloff = max(0.0, 1.0 - dot(separation, separation));
        result += (1.0 - result) * (nearLight.w * falloff * falloff * (.095 + .11 * rim));
    }
    result = mix(result, float3(mix(.06, .96, dark)), contrast * rim * .85);
    float coverage = maskAperture > .5 ? clamp(depth + .5, 0.0, 1.0) : 1.0;
    return half4(result * coverage, coverage);
}
"""
