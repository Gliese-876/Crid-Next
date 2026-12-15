package cn.crid.next.ui

import android.content.Context
import androidx.compose.material3.ColorScheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.dynamicDarkColorScheme
import androidx.compose.material3.dynamicLightColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalContext

@Composable
internal fun rememberAppColorScheme(dark: Boolean): ColorScheme {
    val context = LocalContext.current
    return remember(context, LocalConfiguration.current, dark) {
        appColorScheme(context, dark)
    }
}

/** Android supplies the user's palette independently of the app's light or dark preference. */
internal fun appColorScheme(context: Context, dark: Boolean): ColorScheme = when {
    dark -> dynamicDarkColorScheme(context)
    else -> dynamicLightColorScheme(context)
}

/** Paper and ink remain predictable on other displays and in print. */
fun cridColorScheme(dark: Boolean): ColorScheme = if (dark) {
    darkColorScheme(
        primary = Color(0xFFADC9FF), onPrimary = Color(0xFF092C63),
        primaryContainer = Color(0xFF223F6A), onPrimaryContainer = Color(0xFFDDEAFF),
        secondary = Color(0xFF82D5C0), background = Color(0xFF10151E), surface = Color(0xFF10151E),
        onSurface = Color(0xFFF2F5FC), onSurfaceVariant = Color(0xFFB8C3D7), outlineVariant = Color(0xFF465367),
        surfaceContainerLow = Color(0xFF171F2B), surfaceContainer = Color(0xFF1E2838),
    )
} else {
    lightColorScheme(
        primary = Color(0xFF245ABC), onPrimary = Color.White,
        primaryContainer = Color(0xFFDCE8FF), onPrimaryContainer = Color(0xFF0E326A),
        secondary = Color(0xFF176B60), background = Color(0xFFFBFCFF), surface = Color(0xFFFBFCFF),
        onSurface = Color(0xFF13233B), onSurfaceVariant = Color(0xFF4F6077), outlineVariant = Color(0xFFB8C6DA),
        surfaceContainerLow = Color(0xFFF2F5FB), surfaceContainer = Color(0xFFEAF0FA),
    )
}
