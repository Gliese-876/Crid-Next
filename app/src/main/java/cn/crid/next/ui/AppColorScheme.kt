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
internal fun rememberAppColorScheme(dark: Boolean, liquidGlass: Boolean): ColorScheme {
    val context = LocalContext.current
    return remember(context, LocalConfiguration.current, dark, liquidGlass) {
        appColorScheme(context, dark, liquidGlass)
    }
}

/** Android supplies the user's palette independently of the app's light or dark preference. */
internal fun appColorScheme(context: Context, dark: Boolean, liquidGlass: Boolean): ColorScheme = when {
    liquidGlass -> cridColorScheme(dark).withLiquidGlassColors(dark)
    dark -> dynamicDarkColorScheme(context)
    else -> dynamicLightColorScheme(context)
}

/** Exports and glass surfaces retain their palette when the system accent changes. */
fun cridColorScheme(dark: Boolean): ColorScheme = if (dark) {
    darkColorScheme(
        primary = Color(0xFFC8BEFF), onPrimary = Color(0xFF30245E),
        primaryContainer = Color(0xFF493B78), secondary = Color(0xFFB5C5FF),
        background = Color(0xFF121219), surface = Color(0xFF121219),
        surfaceContainerLow = Color(0xFF1C1B25), surfaceContainer = Color(0xFF23222E),
    )
} else {
    lightColorScheme(
        primary = Color(0xFF6650AA), onPrimary = Color.White,
        primaryContainer = Color(0xFFE9E0FF), onPrimaryContainer = Color(0xFF2A194D),
        secondary = Color(0xFF526AB3), background = Color(0xFFFAF9FE),
        surface = Color(0xFFFAF9FE), surfaceContainerLow = Color(0xFFF0EEF8),
        surfaceContainer = Color(0xFFEAE7F3),
    )
}

internal fun ColorScheme.withLiquidGlassColors(dark: Boolean): ColorScheme = if (dark) {
    copy(
        background = Color(0xFF101012), surface = Color(0xFF1C1C1E),
        surfaceContainerLow = Color(0xFF202022), surfaceContainer = Color(0xFF29292C),
    )
} else {
    copy(
        background = Color(0xFFF6F6F8), surface = Color.White,
        surfaceContainerLow = Color(0xFFF3F3F5), surfaceContainer = Color(0xFFEDEDF0),
    )
}
