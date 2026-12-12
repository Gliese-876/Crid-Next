package cn.crid.next.ui

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Handler
import android.os.HandlerThread
import android.os.Trace
import android.view.Display
import android.view.Surface
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.geometry.Offset
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch

internal data class GlassPose(val tilt: Offset, val sensorType: Int)

/** Raw acceleration supplies a direction while the fused gravity sensor warms up. */
internal class GlassPoseSelection {
    private val acceleration = GlassGravityFilter(accelerometer = true)
    private val gravity = GlassGravityFilter(accelerometer = false)
    var usingGravity = false
        private set

    fun sample(type: Int, x: Float, y: Float, z: Float, rotation: Int, timestamp: Long): GlassPose? {
        // Some drivers first deliver an all-zero vector. A face-up device still
        // has gravity on the z axis, whereas a near-zero vector has no useful direction.
        val magnitudeSquared = x * x + y * y + z * z
        if (timestamp <= 0 || !magnitudeSquared.isFinite() || magnitudeSquared < 1f) return null
        val filter = when (type) {
            Sensor.TYPE_GRAVITY -> { usingGravity = true; gravity }
            Sensor.TYPE_ACCELEROMETER -> if (usingGravity) return null else acceleration
            else -> return null
        }
        return GlassPose(filter.sample(x, y, rotation, timestamp), type)
    }
}

internal val LocalWindowGlassOrientation = staticCompositionLocalOf<WindowGlassOrientation?> { null }

/** A resumed window owns one stream. Registration and sensor delivery can run during
 * the first Compose layout, and the first consumer can use the latest reading immediately. */
internal class WindowGlassOrientation(context: Context) {
    private val application = context.applicationContext
    private var readings: MutableStateFlow<GlassPose?>? = null
    private var displayId: Int? = null
    private var registration: Job? = null
    val latest: GlassPose? get() = readings?.value

    fun start(scope: CoroutineScope, display: Display?): StateFlow<GlassPose?> {
        readings?.takeIf { display == null || displayId == display.displayId }?.let { return it }
        stop()
        val output = MutableStateFlow<GlassPose?>(null)
        readings = output
        displayId = display?.displayId
        registration = scope.launch(Dispatchers.IO) {
            val manager = application.getSystemService(SensorManager::class.java) ?: return@launch
            val accel = manager.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)
            val thread = HandlerThread("Crid glass pose").apply { start() }
            val handler = Handler(thread.looper)
            val selection = GlassPoseSelection()
            val listener = object : SensorEventListener {
                override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
                override fun onSensorChanged(event: SensorEvent) {
                    val v = event.values
                    val pose = selection.sample(event.sensor.type, v[0], v[1], v[2],
                        display?.rotation ?: Surface.ROTATION_0, event.timestamp) ?: return
                    if (output.value?.sensorType != pose.sensorType) {
                        Trace.beginSection(if (selection.usingGravity) "CridGlass.firstGravity" else "CridGlass.firstAcceleration")
                        try {
                            output.value = pose
                            if (selection.usingGravity && accel != null) manager.unregisterListener(this, accel)
                        } finally { Trace.endSection() }
                    } else output.value = pose
                }
            }
            fun register(sensor: Sensor?): Boolean = sensor != null && try {
                manager.registerListener(listener, sensor, SensorManager.SENSOR_DELAY_GAME, handler)
            } catch (_: SecurityException) { false }
            try {
                val raw = register(accel)
                val fused = register(manager.getDefaultSensor(Sensor.TYPE_GRAVITY))
                if (raw || fused) awaitCancellation()
            } finally {
                try { manager.unregisterListener(listener) } finally { thread.quitSafely() }
            }
        }
        return output
    }

    fun stop() {
        registration?.cancel()
        registration = null
        readings = null
    }
}
