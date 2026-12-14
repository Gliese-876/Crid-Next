package cn.crid.next.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class GlassAppearanceTest {
    @Test fun highContrastBackingSwitchesWithTheInkOnBrightAndDarkPages() {
        val appearance = GlassAppearance(initialDark = false)
        for (light in listOf(0f, 1f)) {
            appearance.update(light, 0f)
            for (step in 0..10) {
                appearance.darkness = step / 10f
                assertEquals(appearance.darkness, appearance.surfaceDarkness(0f), 0f)
                assertEquals(if (appearance.dark) 1f else 0f, appearance.surfaceDarkness(.5f), 0f)
            }
        }
    }

    @Test fun onlyRepeatedEdgesNeedExtraScatteringAndItSubsidesOnBlankPaper() {
        val appearance = GlassAppearance(initialDark = false)
        for ((detail, level) in listOf(0f to 0, .5f to 0, .75f to 1, 1f to 2, 0f to 0)) {
            appearance.detail = detail
            assertEquals(level, appearance.diffusionLevel)
        }
    }

    @Test fun midtonesRetainTheLastDarkOrLightAppearance() {
        val appearance = GlassAppearance(initialDark = false)
        appearance.update(.30f, 0f)
        appearance.update(.50f, 0f)
        assertTrue(appearance.targetDark)
        appearance.update(.70f, 0f)
        appearance.update(.50f, 0f)
        assertFalse(appearance.targetDark)
    }

    @Test fun largeSurfacesRetainWindowAppearanceWhileDetailStillResponds() {
        val appearance = GlassAppearance(initialDark = true, allowPolarityChange = false)
        appearance.update(1f, 1f)
        assertTrue(appearance.targetDark)
        assertEquals(1f, appearance.targetDetail, 0f)
        assertEquals(0f, appearance.detail, 0f)
        appearance.update(.8f, 0f)
        assertEquals(0f, appearance.targetDetail, 0f)
    }
}
