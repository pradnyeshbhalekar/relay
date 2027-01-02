package local.relay.companion

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** The Mac, as the counterpart of the phone that the Mac app draws. Its screen is off while it isn't connected. */
@Composable
fun MacPicture(isConnected: Boolean, modifier: Modifier = Modifier, width: Dp = 192.dp) {
    Box(modifier.size(width, width * 0.604f), contentAlignment = Alignment.TopCenter) {
        Canvas(Modifier.size(width, width * 0.604f)) {
            // Drawn on a grid of 192 by 116.
            scale(size.width / 192f, pivot = Offset.Zero) {
                val screen = if (isConnected) listOf(Color(0xFF44474F), Color(0xFF2C2E34)) else List(2) { Color(0xFF1C1D21) }
                mac(Brush.linearGradient(screen))
            }
        }
        Image(
            painterResource(R.drawable.logo_on_dark), contentDescription = null,
            Modifier.offset(y = width * 0.2f).size(width * 0.3f, width * 0.178f).alpha(if (isConnected) 1f else 0.3f))
    }
}

fun DrawScope.mac(screen: Brush) {
    fun box(color: Color, x: Float, y: Float, width: Float, height: Float, corner: Float) =
        drawRoundRect(color, Offset(x, y), Size(width, height), CornerRadius(corner))
    box(Color(0xFFA3A6AC), 20f, 1f, 152f, 108f, 9f)
    box(Color(0xFF0B0C0E), 21f, 2f, 150f, 107f, 8f)
    drawRoundRect(screen, Offset(24.5f, 5.5f), Size(143f, 98f), CornerRadius(5f))
    // The camera.
    box(Color(0xFF0B0C0E), 86f, 3f, 20f, 7f, 2.5f)
    val base = Path().apply {
        addRoundRect(RoundRect(
            2f, 107f, 190f, 116f, topLeftCornerRadius = CornerRadius(1.5f), topRightCornerRadius = CornerRadius(1.5f),
            bottomRightCornerRadius = CornerRadius(8f), bottomLeftCornerRadius = CornerRadius(8f)))
    }
    drawPath(base, Brush.verticalGradient(
        0f to Color(0xFFE2E4E8), 0.3f to Color(0xFFC3C6CC), 1f to Color(0xFF7E8187), startY = 107f, endY = 116f))
    // Where you open the lid.
    val grip = Path().apply {
        addRoundRect(RoundRect(
            80f, 107f, 112f, 110.5f, bottomRightCornerRadius = CornerRadius(3f), bottomLeftCornerRadius = CornerRadius(3f)))
    }
    drawPath(grip, Color(0xFF8A8D93))
}
