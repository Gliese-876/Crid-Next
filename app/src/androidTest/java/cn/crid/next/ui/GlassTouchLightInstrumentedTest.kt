package cn.crid.next.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.MotionDurationScale
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toPixelMap
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.junit4.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test

class GlassTouchLightInstrumentedTest {
    @get:Rule val compose = createComposeRule(effectContext = object : MotionDurationScale {
        override val scaleFactor = 1f
    })

    private var clicks = 0
    private lateinit var motion: GlassMotion

    private fun install(motionEnabled: Boolean) {
        motion = GlassMotion(motionEnabled)
        val backdrop = SolidColorBackdrop(Color(0xFF44474C))
        compose.setContent {
            CompositionLocalProvider(LocalGlassMotion provides motion) {
                Box(Modifier.fillMaxSize().background(backdrop.color), contentAlignment = Alignment.Center) {
                    Box(Modifier.size(258.dp, 48.dp)) {
                        for ((label, x) in listOf("pressed" to 0, "near" to 54, "far" to 210)) {
                            Box(Modifier.offset(x = x.dp).size(48.dp).testTag(label)
                                .liquidGlassSurface(backdrop, CircleShape, dark = true)
                                .clickable { clicks++ })
                        }
                    }
                }
            }
        }
    }

    private fun interior(tag: String): Float {
        val p = compose.onNodeWithTag(tag).captureToImage().toPixelMap()
        val cx = p.width / 2
        val cy = p.height / 2
        var sum = 0f
        for (y in cy-3..cy+3) for (x in cx-3..cx+3) sum += p[x, y].green
        return sum / 49
    }

    @Test fun pressLightsTheNeighborThenSettlesAndLeavesTheDistantSurfaceStill() {
        install(motionEnabled = true)
        val near = interior("near")
        val far = interior("far")
        val source = compose.onNodeWithTag("pressed")
        source.performTouchInput { down(center) }
        val lit = interior("near")
        compose.runOnIdle {
            val strength = motion.lightSource?.lightStrength ?: 0f
            assertTrue("Press should emit light (strength=$strength)", strength > .1f)
            assertTrue("Light should reach the adjacent capsule (rest=$near, held=$lit)", lit > near + .006f)
        }
        assertEquals("The distant capsule stays at rest", far, interior("far"), .005f)
        source.performTouchInput { up() }
        assertEquals(near, interior("near"), .005f)
        compose.runOnIdle { assertEquals(1, clicks) }
    }

    @Test fun reducedMotionKeepsTheFeedbackOnTheTouchedControl() {
        install(motionEnabled = false)
        val near = interior("near")
        val source = compose.onNodeWithTag("pressed")
        source.performTouchInput { down(center) }
        assertEquals(near, interior("near"), .005f)
        source.performTouchInput { up() }
        compose.runOnIdle { assertEquals(1, clicks) }
    }
}
