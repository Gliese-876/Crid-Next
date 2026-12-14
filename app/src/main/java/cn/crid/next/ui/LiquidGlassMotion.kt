package cn.crid.next.ui

import android.hardware.SensorManager
import android.os.Trace
import android.view.Surface
import android.view.View
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.VectorConverter
import androidx.compose.animation.core.spring
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.isSpecified
import androidx.compose.ui.graphics.TransformOrigin
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.input.pointer.PointerEventPass
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.LayoutCoordinates
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch
import kotlin.math.abs
import kotlin.math.exp

@Stable
internal class GlassMotion(val motionEnabled: Boolean, private val initialPose: (() -> Offset?)? = null) {
    var tilt by mutableStateOf(if (motionEnabled) initialPose?.invoke() ?: Offset.Zero else Offset.Zero)
        internal set
    // Main-thread only. A pose already available during layout belongs in the
    // first optical draw; only a correction to a visible surface needs easing.
    internal var hasDrawnGlass = false
        private set
    internal var lightSource by mutableStateOf<GlassTouch?>(null)

    fun tiltForDraw(): Offset {
        if (!hasDrawnGlass) {
            hasDrawnGlass = true
            // A worker can receive a pose while the UI thread is still measuring.
            // Read it here rather than waiting for the main-thread collector's next turn.
            val ready = if (motionEnabled) initialPose?.invoke() else null
            Trace.beginSection(if (ready == null) "CridGlass.firstDraw.neutral" else "CridGlass.firstDraw.pose")
            try { if (ready != null) tilt = ready } finally { Trace.endSection() }
        }
        return tilt
    }
}

internal val LocalGlassMotion = staticCompositionLocalOf { GlassMotion(true) }

private val firstPoseSpring = spring<Offset>(1f, 600f, visibilityThreshold = Offset(.002f, .002f))

/** Acquire the first usable pose from the light already on screen. Subsequent samples
 * follow the gravity filter directly. The sensor can also supply just one reading. */
internal class GlassTiltTransition(private val motion: GlassMotion, private val scope: CoroutineScope) {
    private val visible by lazy(LazyThreadSafetyMode.NONE) { Animatable(motion.tilt, Offset.VectorConverter) }
    private var target = motion.tilt
    private var acquisition: Job? = null
    private var tracking = false
    private var stopped = false

    fun update(value: Offset) {
        if (stopped || value == target) return
        target = value
        if (tracking || !motion.hasDrawnGlass || (acquisition == null && value == motion.tilt)) {
            tracking = true
            motion.tilt = value
            return
        }
        // A second reading can arrive before the first one settles. Animatable
        // retargets from the displayed direction and carries its current velocity.
        acquisition = scope.launch(start = CoroutineStart.UNDISPATCHED) {
            visible.animateTo(value, firstPoseSpring) { motion.tilt = this.value }
            tracking = true
        }
    }

    fun stop() {
        stopped = true
        acquisition?.cancel()
    }
}

/** A single sensor listener supplies all visible glass in this window. */
@Composable
internal fun ProvideGlassMotion(enabled: Boolean, content: @Composable () -> Unit) {
    val scope = rememberCoroutineScope()
    val durationScale = scope.coroutineContext[MotionDurationScale]
    val animated = enabled && (durationScale?.scaleFactor ?: 1f) > 0f
    val view = LocalView.current
    val orientation = LocalWindowGlassOrientation.current ?: remember(view) { WindowGlassOrientation(view.context) }
    val motion = remember(animated, orientation) {
        GlassMotion(animated) { orientation.latest?.tilt }
    }
    if (animated) {
        LifecycleResumeEffect(view, motion, orientation) {
            val poses = orientation.start(scope, view.display)
            var light = GlassTiltTransition(motion, scope)
            var sensorType: Int? = null
            val updates = scope.launch(start = CoroutineStart.UNDISPATCHED) {
                poses.filterNotNull().collect { pose ->
                    if (sensorType != null && sensorType != pose.sensorType) {
                        light.stop()
                        light = GlassTiltTransition(motion, scope)
                    }
                    sensorType = pose.sensorType
                    light.update(pose.tilt)
                }
            }
            onPauseOrDispose {
                updates.cancel()
                light.stop()
                orientation.stop()
            }
        }
    } else {
        DisposableEffect(orientation) {
            orientation.stop()
            onDispose { }
        }
    }
    CompositionLocalProvider(LocalGlassMotion provides motion, content = content)
}

/** Project gravity onto the screen, with a longer filter for accelerometers that also report hand motion. */
internal class GlassGravityFilter(accelerometer: Boolean) {
    private val responseSeconds = if (accelerometer) .22 else .065
    private var lastSample = 0L
    private var filtered = Offset.Zero
    private var published = Offset.Zero

    fun sample(x: Float, y: Float, rotation: Int, timeNanos: Long): Offset {
        if (!x.isFinite() || !y.isFinite() || timeNanos <= lastSample) return published
        val reading = Offset(x, y) / SensorManager.GRAVITY_EARTH
        val projected = reading / reading.getDistance().coerceAtLeast(1f)
        val seconds = (timeNanos - lastSample) * 1e-9
        val weight = if (lastSample == 0L) 1f else (1.0 - exp(-seconds / responseSeconds)).toFloat()
        lastSample = timeNanos
        filtered += (projected - filtered) * weight
        // Android reports support force in natural-device axes. UI y points down.
        val downhill = when (rotation) {
            Surface.ROTATION_90 -> Offset(filtered.y, filtered.x)
            Surface.ROTATION_180 -> Offset(filtered.x, -filtered.y)
            Surface.ROTATION_270 -> Offset(-filtered.y, -filtered.x)
            else -> Offset(-filtered.x, filtered.y)
        }
        // Under half a degree of sensor jitter should not wake every shader on an idle screen.
        if ((downhill - published).getDistanceSquared() > .008f * .008f) published = downhill
        return published
    }
}

private val pressureSpring = spring<Float>(dampingRatio = .64f, stiffness = 680f, visibilityThreshold = .001f)
private val pullSpring = spring(dampingRatio = .66f, stiffness = 390f, visibilityThreshold = Offset(.001f, .001f))
private val lightSpring = spring<Float>(dampingRatio = 1f, stiffness = 24f, visibilityThreshold = .01f)

private class TouchSprings {
    val compression = Animatable(0f)
    val extension = Animatable(Offset.Zero, Offset.VectorConverter)
    val spill = Animatable(0f)
}

@Stable
internal class GlassTouch(
    internal val motion: GlassMotion, internal val window: View, private val scope: CoroutineScope,
) {
    val motionEnabled: Boolean get() = motion.motionEnabled
    // Many controls are never pressed, and some surfaces only display light.
    // Allocate their animation state on first contact and reuse it across gestures.
    private var springs by mutableStateOf<TouchSprings?>(null)
    private var pressed by mutableStateOf(false)
    var position by mutableStateOf(Offset(.5f, .5f))
        private set
    private var origin = Offset.Zero
    private var inputCoordinates: LayoutCoordinates? = null
    internal var lightPosition by mutableStateOf(Offset.Unspecified)
        private set
    internal var lightBounds by mutableStateOf(Rect.Zero)
        private set
    // Some light follows contact immediately. The diffuse contribution grows and
    // recedes more slowly, as in the Play capsule in WWDC25 session 219 at 731s.
    val lightStrength: Float get() = springs?.let {
        (.30f * it.compression.value + .70f * it.spill.value).coerceIn(0f, 1f)
    } ?: 0f

    internal fun placeInput(coordinates: LayoutCoordinates) {
        inputCoordinates = coordinates
        if (motion.lightSource !== this) return
        lightBounds = coordinates.boundsInWindow()
        if (lightPosition.isSpecified && !lightBounds.contains(lightPosition)) lightPosition = Offset.Unspecified
    }

    internal fun locateLight(raw: Offset, acquire: Boolean) {
        if (!motionEnabled || (!acquire && motion.lightSource !== this)) return
        val coords = inputCoordinates?.takeIf { it.isAttached } ?: return
        val bounds = coords.boundsInWindow()
        val point = coords.localToWindow(raw)
        lightBounds = bounds
        lightPosition = if (bounds.contains(point)) point else Offset.Unspecified
        if (acquire && bounds.contains(point)) {
            motion.lightSource = this
            springs?.let { scope.launch { it.spill.animateTo(1f, lightSpring) } }
        }
    }

    internal fun clearLight() {
        if (motion.lightSource === this) motion.lightSource = null
    }

    val pressure: Float get() = when {
        motionEnabled -> springs?.compression?.value ?: 0f
        pressed -> .55f
        else -> 0f
    }
    val pull: Offset get() = springs?.extension?.value ?: Offset.Zero

    internal fun down(point: Offset) {
        origin = point
        position = point
        pressed = true
        if (motionEnabled) {
            val active = springs ?: TouchSprings().also { springs = it }
            scope.launch { active.compression.animateTo(1f, pressureSpring) }
        }
    }

    internal fun move(point: Offset) {
        if (position == point) return
        position = point
        val target = point - origin
        // A new target interrupts the running spring with its current velocity intact.
        springs?.let { scope.launch { it.extension.animateTo(target, pullSpring) } }
    }

    internal fun release() {
        pressed = false
        val active = springs ?: return
        scope.launch { active.compression.animateTo(0f, pressureSpring) }
        if (active.spill.value != 0f || motion.lightSource === this) scope.launch {
            active.spill.animateTo(0f, lightSpring)
            if (!pressed) clearLight()
        }
        scope.launch { active.extension.animateTo(Offset.Zero, pullSpring) }
    }
}

@Composable
internal fun rememberGlassTouch(): GlassTouch {
    val motion = LocalGlassMotion.current
    val window = LocalView.current.rootView
    val scope = rememberCoroutineScope()
    val touch = remember(motion, window, scope) { GlassTouch(motion, window, scope) }
    DisposableEffect(touch) { onDispose { touch.clearLight() } }
    return touch
}

/** Observe child gestures without taking the click or scroll. Pointer space stays fixed as the layer flexes. */
internal fun Modifier.glassTouch(touch: GlassTouch, deform: Boolean = true): Modifier {
    val input = onGloballyPositioned(touch::placeInput).pointerInput(touch) {
        fun point(px: Offset) = Offset(
            (px.x / size.width.coerceAtLeast(1)).coerceIn(0f, 1f),
            (px.y / size.height.coerceAtLeast(1)).coerceIn(0f, 1f),
        )
        awaitEachGesture {
            val down = awaitFirstDown(requireUnconsumed = false, pass = PointerEventPass.Initial)
            touch.down(point(down.position))
            touch.locateLight(down.position, acquire = true)
            try {
                while (true) {
                    val change = awaitPointerEvent(PointerEventPass.Initial).changes.firstOrNull { it.id == down.id }
                    if (change == null || !change.pressed) break
                    touch.move(point(change.position))
                    touch.locateLight(change.position, acquire = false)
                }
            } finally {
                touch.release()
            }
        }
    }
    if (!deform || !touch.motionEnabled) return input
    return input.graphicsLayer {
        val pressure = touch.pressure
        val pull = touch.pull
        // Limit deformation in pixels so a long rail or tab bar cannot stretch like a small button.
        val depth = minOf(size.minDimension * .045f, 3.dp.toPx())
        val stretch = abs(pull.x) - abs(pull.y)
        scaleX = 1f + depth * (stretch - pressure) / size.width.coerceAtLeast(1f)
        scaleY = 1f - depth * (stretch + pressure) / size.height.coerceAtLeast(1f)
        translationX = depth * pull.x
        translationY = depth * pull.y
        transformOrigin = TransformOrigin(touch.position.x, touch.position.y)
    }
}
