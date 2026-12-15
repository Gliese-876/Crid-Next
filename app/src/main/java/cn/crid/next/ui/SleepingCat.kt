package cn.crid.next.ui

import android.graphics.drawable.Animatable2
import android.graphics.drawable.AnimatedVectorDrawable
import android.graphics.drawable.Drawable
import android.os.SystemClock
import android.widget.ImageView
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalResources
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.compose.ui.window.Dialog
import androidx.lifecycle.compose.LifecycleResumeEffect
import cn.crid.next.R

internal class CatTaps {
    private var count = 0
    private var last = 0L

    fun tap(now: Long = SystemClock.uptimeMillis()): Boolean {
        if (now - last > 650L) count = 0
        last = now
        if (++count < 3) return false
        count = 0
        return true
    }
}

@Composable
internal fun SleepingCatDialog(text: UiText, dismiss: () -> Unit) {
    Dialog(onDismissRequest = dismiss) {
        Surface(shape = MaterialTheme.shapes.extraLarge,
            color = MaterialTheme.colorScheme.surfaceContainerHigh,
            modifier = Modifier.widthIn(max = 476.dp).fillMaxWidth().testTag("sleeping_cat")) {
            Box(contentAlignment = Alignment.Center) {
                NapPicture(text, Modifier.padding(start = 20.dp, end = 20.dp, top = 48.dp, bottom = 32.dp))
                IconButton(onClick = dismiss, modifier = Modifier.align(Alignment.TopEnd).padding(4.dp)
                    .testTag("nap_close").semantics { contentDescription = text.t("关闭", "Close") }) {
                    AppGlyph("close")
                }
            }
        }
    }
}

@Composable
private fun NapPicture(text: UiText, modifier: Modifier) {
    val theme = LocalContext.current.theme
    val resources = LocalResources.current
    val dark = MaterialTheme.colorScheme.surface.luminance() < .5f
    val animated = LocalMotionEnabled.current
    var stirring by remember(animated) { mutableStateOf(false) }
    val id = when {
        !animated -> if (dark) R.drawable.widget_scene_rest_dark else R.drawable.widget_scene_rest_light
        stirring -> if (dark) R.drawable.nap_stir_dark else R.drawable.nap_stir_light
        else -> if (dark) R.drawable.nap_sleep_dark else R.drawable.nap_sleep_light
    }
    // Only the vector groups animate. The book, text layout and host window
    // don't have to redraw on every frame of the breathing cycle.
    val drawing = remember(resources, theme, id) { resources.getDrawable(id, theme).mutate() }
    val target = modifier.fillMaxWidth().aspectRatio(2f).testTag("nap_picture")
        .semantics { contentDescription = text.t("睡着的小猫", "Sleeping cat", "睡著的小貓") }
    val touch = remember { MutableInteractionSource() }
    Box(
        if (animated) target.clickable(
            interactionSource = touch, indication = null, role = Role.Button,
            onClick = { stirring = true },
        ) else target,
    ) {
        AndroidView(
            factory = {
                ImageView(it).apply {
                    scaleType = ImageView.ScaleType.FIT_CENTER
                    importantForAccessibility = ImageView.IMPORTANT_FOR_ACCESSIBILITY_NO
                }
            },
            update = { it.setImageDrawable(drawing) },
            modifier = Modifier.fillMaxSize(),
        )
    }
    LifecycleResumeEffect(drawing) {
        val vector = drawing as? AnimatedVectorDrawable
        if (stirring) vector?.registerAnimationCallback(object : Animatable2.AnimationCallback() {
            override fun onAnimationEnd(drawable: Drawable?) { stirring = false }
        })
        vector?.start()
        onPauseOrDispose {
            vector?.clearAnimationCallbacks()
            vector?.stop()
        }
    }
}
