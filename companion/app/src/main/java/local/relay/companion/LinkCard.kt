package local.relay.companion

import androidx.compose.animation.core.FastOutSlowInEasing
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.State
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp

/** The phone and the Mac, and whether they're connected. */
@Composable
fun LinkCard(phone: PhoneState) {
    val colors = MaterialTheme.colorScheme
    val isConnected = phone.isConnected
    val text = if (isConnected) Color.White else colors.onSurface
    val background = if (isConnected) {
        Brush.linearGradient(0f to Color(0xFF5C96FF), 0.4f to Brand, 1f to Color(0xFF1746DC))
    } else {
        SolidColor(colors.surfaceContainerHighest)
    }
    Column(
        Modifier.fillMaxWidth().clip(MaterialTheme.shapes.extraLarge).background(background).padding(24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Drawing(text, if (isConnected) movingDot() else null)
        // Read out by TalkBack when it changes.
        Column(
            Modifier.padding(top = 16.dp).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(
                if (isConnected) "Connected" else "Looking for your Mac", color = text, textAlign = TextAlign.Center,
                fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.headlineSmall)
            val detail = if (isConnected) phone.mac?.summary else "Open Relay there, on the same Wi-Fi"
            if (detail != null) {
                Text(
                    detail, Modifier.padding(top = 4.dp), color = text, textAlign = TextAlign.Center,
                    style = MaterialTheme.typography.bodyLarge)
            }
        }
    }
}

private val MacInfo.summary get() = when {
    battery == null -> name
    isCharging -> "$name · $battery%, charging"
    else -> "$name · $battery% battery"
}

/**
 * From 0 at the phone to 1 at the Mac, and back. Compose stops it while Relay isn't on the screen, and
 * keeps it still when animations are turned off in the phone's settings.
 */
@Composable
private fun movingDot(): State<Float> = rememberInfiniteTransition().animateFloat(
    0f, 1f, infiniteRepeatable(tween(1800, easing = FastOutSlowInEasing), RepeatMode.Reverse))

/** Drawn on a grid of 248 by 88. The dot is only read while drawing, so moving it doesn't rebuild the screen. */
@Composable
private fun Drawing(color: Color, dot: State<Float>?) = Canvas(
    Modifier.widthIn(max = 260.dp).fillMaxWidth().aspectRatio(248f / 88f),
) {
    scale(size.width / 248f, pivot = Offset.Zero) {
        val line = Stroke(3.5f, cap = StrokeCap.Round)
        fun screen(x: Float, y: Float, width: Float, height: Float, corner: Float) {
            drawRoundRect(color.copy(alpha = 0.16f), Offset(x, y), Size(width, height), CornerRadius(corner))
            drawRoundRect(color, Offset(x, y), Size(width, height), CornerRadius(corner), style = line)
        }
        screen(2f, 4f, 42f, 80f, 10f)
        drawLine(color, Offset(18f, 74f), Offset(28f, 74f), 3.5f, StrokeCap.Round)
        screen(154f, 14f, 82f, 54f, 7f)
        drawLine(color, Offset(144f, 78f), Offset(246f, 78f), 3.5f, StrokeCap.Round)
        val start = 58f
        val end = 140f
        drawLine(
            color.copy(alpha = if (dot == null) 0.6f else 0.9f), Offset(start, 41f), Offset(end, 41f), 3.5f,
            StrokeCap.Round, PathEffect.dashPathEffect(floatArrayOf(0.1f, 10.15f)))
        if (dot != null) drawCircle(color, 6.5f, Offset(start + (end - start) * dot.value, 41f))
    }
}
