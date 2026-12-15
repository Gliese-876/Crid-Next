package cn.crid.next.ui

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.dp
import cn.crid.next.R

internal enum class IllustrationScene { PLANNING, REST, FINISHED, IMPORT }

/** The same VectorDrawables are used by Compose and the launcher. Select the variant
 * from the actual surface because the app can override the device's night setting. */
@Composable
internal fun AppIllustration(scene: IllustrationScene, modifier: Modifier = Modifier) {
    val dark = MaterialTheme.colorScheme.surface.luminance() < .5f
    val resource = when (scene) {
        IllustrationScene.PLANNING -> if (dark) R.drawable.widget_scene_prepare_dark else R.drawable.widget_scene_prepare_light
        IllustrationScene.REST -> if (dark) R.drawable.widget_scene_rest_dark else R.drawable.widget_scene_rest_light
        IllustrationScene.FINISHED -> if (dark) R.drawable.widget_scene_finished_dark else R.drawable.widget_scene_finished_light
        IllustrationScene.IMPORT -> if (dark) R.drawable.scene_import_dark else R.drawable.scene_import_light
    }
    Image(
        painter = painterResource(resource),
        contentDescription = null,
        modifier = modifier.fillMaxWidth().height(160.dp),
        contentScale = ContentScale.Fit,
    )
}
