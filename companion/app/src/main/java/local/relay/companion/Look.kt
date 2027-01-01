package local.relay.companion

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.sp

/** Relay's blue, and the only accent. For filled areas with white on them; text uses the theme's primary colour instead. */
val Brand = Color(0xFF2F6BFF)

/** The dot next to the status, in the same colours as on the Mac. */
val Connected = Color(0xFF34C759)
val Searching = Color(0xFFFF9500)

/** Everything except the accent is grey, like the Mac app. */
private val light = lightColorScheme(
    primary = Color(0xFF1F55DB),
    onPrimary = Color.White,
    primaryContainer = Brand,
    onPrimaryContainer = Color.White,
    secondaryContainer = Color(0xFFECECED),
    onSecondaryContainer = Color(0xFF1D1D1F),
    background = Color.White,
    onBackground = Color(0xFF1D1D1F),
    surface = Color.White,
    onSurface = Color(0xFF1D1D1F),
    onSurfaceVariant = Color(0xFF626266),
    surfaceContainer = Color(0xFFF5F5F6),
    surfaceContainerHigh = Color(0xFFF5F5F6),
    surfaceContainerHighest = Color(0xFFECECED),
    outlineVariant = Color(0xFFE2E2E4),
)

private val dark = darkColorScheme(
    primary = Color(0xFF9DB9FF),
    onPrimary = Color(0xFF0B2868),
    primaryContainer = Brand,
    onPrimaryContainer = Color.White,
    secondaryContainer = Color(0xFF303032),
    onSecondaryContainer = Color(0xFFE8E8EA),
    background = Color(0xFF1C1C1D),
    onBackground = Color(0xFFE8E8EA),
    surface = Color(0xFF1C1C1D),
    onSurface = Color(0xFFE8E8EA),
    onSurfaceVariant = Color(0xFFA8A8AD),
    surfaceContainer = Color(0xFF262627),
    surfaceContainerHigh = Color(0xFF2C2C2E),
    surfaceContainerHighest = Color(0xFF303032),
    outlineVariant = Color(0xFF38383A),
)

/** Titles are semibold, and everything else is regular. Material spaces out small text more than the Mac does. */
private val type = Typography().run {
    copy(
        headlineMedium = headlineMedium.copy(fontWeight = FontWeight.SemiBold),
        titleLarge = titleLarge.copy(fontWeight = FontWeight.SemiBold),
        titleMedium = titleMedium.copy(letterSpacing = 0.sp),
        titleSmall = titleSmall.copy(fontWeight = FontWeight.SemiBold, letterSpacing = 0.sp),
        bodyLarge = bodyLarge.copy(letterSpacing = 0.sp),
        bodyMedium = bodyMedium.copy(letterSpacing = 0.sp),
        labelLarge = labelLarge.copy(letterSpacing = 0.sp),
    )
}

@Composable
fun Look(content: @Composable () -> Unit) =
    MaterialTheme(colorScheme = if (isSystemInDarkTheme()) dark else light, typography = type, content = content)
