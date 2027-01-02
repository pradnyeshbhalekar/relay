package local.relay.companion

import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Shapes
import androidx.compose.material3.Typography
import androidx.compose.material3.darkColorScheme
import androidx.compose.material3.lightColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.ExperimentalTextApi
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.Font
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontVariation
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.em
import androidx.compose.ui.unit.sp

// The same colours as the website.

/** For controls, with white on it. A touch darker than the website's #2F6BFF, so that small text is easy to read too. */
val Brand = Color(0xFF2D69FF)
/** The orange of the logo. Small text on it has to be [Night], because white is hard to read there. */
val Moon = Color(0xFFF0482E)
/** The ink and the cream of the logo. */
val Night = Color(0xFF16181D)
val Cream = Color(0xFFF3EBDC)
/** On the dark [Hero] card, in light mode too. */
val NightSoft = Color(0xFFB3ADA0)
/** The same where its warm light is. */
val CreamSoft = Color(0xFFD9D0C2)
val NightRaised = Color(0xFF2A2C33)
private val NightSheet = Color(0xFF1D1F25)

/** The dot next to the status, in the same colours as on the Mac. */
val Connected = Color(0xFF34C759)
val Searching = Color(0xFFFF9500)

/** Ink on cream. Cards are [surfaceContainer][androidx.compose.material3.ColorScheme.surfaceContainer]. */
private val light = lightColorScheme(
    primary = Color(0xFF1F55DB),
    onPrimary = Color.White,
    primaryContainer = Brand,
    onPrimaryContainer = Color.White,
    secondaryContainer = Color(0xFFFBF8F1),
    onSecondaryContainer = Night,
    background = Cream,
    onBackground = Night,
    surface = Cream,
    onSurface = Night,
    onSurfaceVariant = Color(0xFF5A564D),
    surfaceContainer = Color(0xFFFBF8F1),
    surfaceContainerHigh = Color(0xFFFBF8F1),
    surfaceContainerHighest = Cream,
    // The card that stays dark.
    inverseSurface = Night,
    inverseOnSurface = Cream,
    outline = Color(0xFFB9B3A5),
    outlineVariant = Night.copy(alpha = 0.12f),
    error = Color(0xFFB3230F),
)

private val dark = darkColorScheme(
    primary = Color(0xFF9DB9FF),
    onPrimary = Color(0xFF0B2868),
    primaryContainer = Brand,
    onPrimaryContainer = Color.White,
    secondaryContainer = NightSheet,
    onSecondaryContainer = Cream,
    background = Night,
    onBackground = Cream,
    surface = Night,
    onSurface = Cream,
    onSurfaceVariant = NightSoft,
    surfaceContainer = NightSheet,
    surfaceContainerHigh = NightSheet,
    surfaceContainerHighest = NightRaised,
    inverseSurface = NightSheet,
    inverseOnSurface = Cream,
    outline = Color(0xFF5C5E66),
    outlineVariant = Cream.copy(alpha = 0.14f),
    error = Color(0xFFFF9A85),
)

private val shapes = Shapes(
    large = RoundedCornerShape(28.dp),
    extraLarge = RoundedCornerShape(36.dp),
)

/** The website's font. One file holds all weights. Android's own font fills in for letters that it doesn't have. */
@OptIn(ExperimentalTextApi::class)
private val grotesk = FontFamily(
    listOf(FontWeight.Normal, FontWeight.Medium, FontWeight.SemiBold, FontWeight.Bold).map {
        Font(R.font.schibsted_grotesk, it, variationSettings = FontVariation.Settings(FontVariation.weight(it.weight)))
    })

/** Titles are large, bold and tight, and everything else is calm. */
private val type = Typography().run {
    fun TextStyle.of(size: Int, line: Int, weight: FontWeight = FontWeight.Normal, spacing: Float = 0f) = copy(
        fontFamily = grotesk, fontSize = size.sp, lineHeight = line.sp, fontWeight = weight, letterSpacing = spacing.em)
    copy(
        displaySmall = displaySmall.of(40, 42, FontWeight.Bold, -0.045f),
        headlineMedium = headlineMedium.of(34, 37, FontWeight.Bold, -0.04f),
        headlineSmall = headlineSmall.of(26, 30, FontWeight.Bold, -0.025f),
        titleLarge = titleLarge.of(21, 26, FontWeight.Bold, -0.02f),
        titleMedium = titleMedium.of(17, 22, FontWeight.SemiBold, -0.01f),
        titleSmall = titleSmall.of(16, 21, FontWeight.SemiBold, -0.01f),
        bodyLarge = bodyLarge.of(17, 24),
        bodyMedium = bodyMedium.of(15, 21),
        bodySmall = bodySmall.of(13, 18),
        labelLarge = labelLarge.of(16, 20, FontWeight.SemiBold),
        labelMedium = labelMedium.of(14, 18, FontWeight.SemiBold),
        labelSmall = labelSmall.of(12, 16, FontWeight.Medium),
    )
}

@Composable
fun Look(content: @Composable () -> Unit) = MaterialTheme(
    colorScheme = if (isSystemInDarkTheme()) dark else light, shapes = shapes, typography = type, content = content)
