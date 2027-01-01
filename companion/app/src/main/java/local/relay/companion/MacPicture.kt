package local.relay.companion

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.RoundRect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** The Mac, as the counterpart of the phone that the Mac app draws. Grey and faded while it isn't connected. */
@Composable
fun MacPicture(isConnected: Boolean, modifier: Modifier = Modifier, width: Dp = 192.dp) {
    Box(modifier.size(width, width * 0.625f).alpha(if (isConnected) 1f else 0.45f), contentAlignment = Alignment.TopCenter) {
        Canvas(Modifier.size(width, width * 0.625f)) {
            // Drawn on a grid of 192 by 120.
            scale(size.width / 192f, pivot = Offset.Zero) { mac(if (isConnected) Brand else Color(0xFF77777B)) }
        }
        Icon(
            painterResource(R.drawable.status), contentDescription = null,
            Modifier.offset(y = width * 0.19f).size(width * 0.19f), tint = Color.White.copy(alpha = 0.9f))
    }
}

fun DrawScope.mac(screen: Color) {
    fun box(color: Color, x: Float, y: Float, width: Float, height: Float, corner: Float) =
        drawRoundRect(color, Offset(x, y), Size(width, height), CornerRadius(corner))
    box(Color(0xFF8A8D93), 20f, 2f, 152f, 106f, 9f)
    box(Color(0xFF17181A), 21.5f, 3.5f, 149f, 104f, 7.5f)
    box(screen, 26f, 8f, 140f, 94f, 4f)
    val base = Path().apply {
        addRoundRect(RoundRect(
            2f, 107f, 190f, 116f, topLeftCornerRadius = CornerRadius(1.5f), topRightCornerRadius = CornerRadius(1.5f),
            bottomRightCornerRadius = CornerRadius(8f), bottomLeftCornerRadius = CornerRadius(8f)))
    }
    drawPath(base, Color(0xFFB4B7BD))
    // Where you open the lid.
    val grip = Path().apply {
        addRoundRect(RoundRect(
            80f, 107f, 112f, 110.5f, bottomRightCornerRadius = CornerRadius(3f), bottomLeftCornerRadius = CornerRadius(3f)))
    }
    drawPath(grip, Color(0xFF8A8D93))
}
