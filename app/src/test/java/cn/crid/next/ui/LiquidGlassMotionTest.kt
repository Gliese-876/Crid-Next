package cn.crid.next.ui

import android.hardware.SensorManager
import android.hardware.Sensor
import android.view.Surface
import androidx.compose.ui.geometry.Offset
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LiquidGlassMotionTest {
    @Test fun accelerationProvidesLightWhileGravityIsLateAndAnEmptyGravityEventCannotTakeOver() {
        val selection = GlassPoseSelection()
        val rotation = Surface.ROTATION_0
        val g = SensorManager.GRAVITY_EARTH
        assertEquals(null, selection.sample(Sensor.TYPE_GRAVITY, 0f, 0f, 0f, rotation, 1L))
        val early = requireNotNull(selection.sample(Sensor.TYPE_ACCELEROMETER, 0f, g, 0f, rotation, 2L))
        assertEquals(Sensor.TYPE_ACCELEROMETER, early.sensorType)
        assertEquals(1f, early.tilt.y, .001f)
        assertEquals(null, selection.sample(Sensor.TYPE_GRAVITY, Float.NaN, 0f, g, rotation, 9L))
        val fused = requireNotNull(selection.sample(Sensor.TYPE_GRAVITY, g, 0f, 0f, rotation, 5_000_000_000L))
        assertEquals(-1f, fused.tilt.x, .001f)
        assertTrue(selection.usingGravity)
        assertEquals(null, selection.sample(Sensor.TYPE_ACCELEROMETER, 0f, g, 0f, rotation, 5_000_000_020L))
    }

    @Test fun gravityAloneCanStartFaceUp() {
        val selection = GlassPoseSelection()
        val pose = requireNotNull(selection.sample(Sensor.TYPE_GRAVITY, 0f, 0f, 9.8f, Surface.ROTATION_0, 1L))
        assertEquals(Offset.Zero, pose.tilt)
        assertTrue(selection.usingGravity)
    }

    @Test fun downhillAlwaysUsesPhysicalScreenCoordinates() {
        val filter = GlassGravityFilter(accelerometer = false)
        val gravity = SensorManager.GRAVITY_EARTH
        val projections = listOf(
            Surface.ROTATION_0 to Offset(-.3f, .4f),
            Surface.ROTATION_90 to Offset(.4f, .3f),
            Surface.ROTATION_180 to Offset(.3f, -.4f),
            Surface.ROTATION_270 to Offset(-.4f, -.3f),
        )
        projections.forEachIndexed { i, (rotation, expected) ->
            val actual = filter.sample(.3f * gravity, .4f * gravity, rotation, 1L + i * 32_000_000L)
            assertEquals(expected.x, actual.x, .0001f)
            assertEquals(expected.y, actual.y, .0001f)
        }
    }

    @Test fun flatSensorNoiseAndOutOfOrderEventsLeaveTheMaterialStill() {
        val filter = GlassGravityFilter(accelerometer = true)
        repeat(15) { i ->
            assertEquals(Offset.Zero, filter.sample(.04f, -.04f, Surface.ROTATION_0, 1L + i * 32_000_000L))
        }
        assertEquals(Offset.Zero, filter.sample(9f, 9f, Surface.ROTATION_0, 1L))
    }

    @Test fun accelerometerSuppressesAHandImpulseAndEveryProjectionIsBounded() {
        fun impulse(accelerometer: Boolean): Offset {
            val filter = GlassGravityFilter(accelerometer)
            filter.sample(0f, 0f, Surface.ROTATION_0, 1L)
            val first = filter.sample(-30f, 30f, Surface.ROTATION_0, 32_000_001L)
            repeat(80) { i ->
                val value = filter.sample(-30f, 30f, Surface.ROTATION_0, 64_000_001L + i * 32_000_000L)
                assertTrue(value.getDistance() <= 1.00001f)
            }
            return first
        }
        val fallback = impulse(accelerometer = true)
        val fused = impulse(accelerometer = false)
        assertTrue(fallback.x > 0f && fallback.y > 0f)
        assertTrue(fallback.getDistance() < fused.getDistance() * .5f)
    }
}
