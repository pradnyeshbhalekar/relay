package local.relay.companion

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color

/** The blue of the icon, for filled areas with white on them. Text uses the theme's primary colour instead. */
val Brand = Color(0xFF2F6BFF)

private val light = lightColorScheme(
    primary = Color(0xFF1F55DB),
    onPrimary = Color.White,
    primaryContainer = Color(0xFFDFE8FF),
    onPrimaryContainer = Color(0xFF12337F),
    secondaryContainer = Color(0xFFDFE8FF),
    tertiaryContainer = Color(0xFFFFE8C2),
    onTertiaryContainer = Color(0xFF4A3000),
    background = Color(0xFFF6F7FB),
    onBackground = Color(0xFF14161D),
    surface = Color(0xFFF6F7FB),
    onSurface = Color(0xFF14161D),
    onSurfaceVariant = Color(0xFF525869),
    surfaceContainer = Color.White,
    surfaceContainerHigh = Color.White,
    surfaceContainerHighest = Color(0xFFE4E7F0),
    outlineVariant = Color(0xFFDDE1EC),
)

private val dark = darkColorScheme(
    primary = Color(0xFFAAC3FF),
    onPrimary = Color(0xFF0B2868),
    primaryContainer = Color(0xFF22366B),
    onPrimaryContainer = Color(0xFFDFE8FF),
    secondaryContainer = Color(0xFF22366B),
    tertiaryContainer = Color(0xFF4B3817),
    onTertiaryContainer = Color(0xFFFFE2B0),
    background = Color(0xFF101218),
    onBackground = Color(0xFFE6E8F0),
    surface = Color(0xFF101218),
    onSurface = Color(0xFFE6E8F0),
    onSurfaceVariant = Color(0xFFB4B9C8),
    surfaceContainer = Color(0xFF1B1E27),
    surfaceContainerHigh = Color(0xFF252935),
    surfaceContainerHighest = Color(0xFF323746),
    outlineVariant = Color(0xFF323746),
)

/** The background and the text of a tile on the home screen. */
enum class TileColors(private val light: Pair<Color, Color>, private val dark: Pair<Color, Color>) {
    PHOTOS(Color(0xFFDCE7FF) to Color(0xFF123A9C), Color(0xFF1C2D5E) to Color(0xFFCFDEFF)),
    FILES(Color(0xFFD6F3EA) to Color(0xFF0B5A44), Color(0xFF12403A) to Color(0xFFC0F0E1)),
    CLIPBOARD(Color(0xFFEBE1FF) to Color(0xFF4C2A9C), Color(0xFF35265F) to Color(0xFFE2D5FF)),
    RING(Color(0xFFFFE6D3) to Color(0xFF8A3C08), Color(0xFF53300F) to Color(0xFFFFDCC0)),
    /** While the Mac rings, so that the way to stop it stands out. */
    RINGING(Color(0xFF8A3C08) to Color.White, Color(0xFFFFDCC0) to Color(0xFF53300F));

    @Composable
    fun now() = if (isSystemInDarkTheme()) dark else light
}

@Composable
fun Look(content: @Composable () -> Unit) =
    MaterialTheme(colorScheme = if (isSystemInDarkTheme()) dark else light, content = content)
