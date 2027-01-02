package local.relay.companion

import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/**
 * The large card at the top of a screen, dark in light mode too. While it [isLit], there's a warm light on it: from below,
 * or wherever [lightX] and [lightY] say, as parts of its size. [reach] is how far it goes.
 */
@Composable
fun Hero(
    modifier: Modifier = Modifier, isLit: Boolean = true, lightX: Float = 0.5f, lightY: Float = 1.15f,
    reach: Dp = 240.dp, content: @Composable ColumnScope.() -> Unit,
) {
    // Fades once when this changes. Compose makes it instant when animations are turned off in the phone's settings.
    val light by animateFloatAsState(if (isLit) 1f else 0f, tween(600))
    Surface(
        modifier.fillMaxWidth(), shape = MaterialTheme.shapes.extraLarge, color = MaterialTheme.colorScheme.inverseSurface,
        contentColor = Cream,
    ) {
        Column(
            Modifier.drawBehind {
                if (light > 0) drawRect(
                    Brush.radialGradient(
                        0f to Moon, 0.25f to Moon.copy(alpha = 0.78f), 0.5f to Moon.copy(alpha = 0.4f),
                        0.75f to Moon.copy(alpha = 0.12f), 1f to Moon.copy(alpha = 0f),
                        center = Offset(size.width * lightX, size.height * lightY), radius = reach.toPx()),
                    alpha = light)
            },
            content = content)
    }
}

/** A [Hero] with one picture. Smaller when there's little room, because what's below it matters more. */
@Composable
fun PictureCard(
    modifier: Modifier = Modifier, height: Dp = 200.dp, isLit: Boolean = true, picture: @Composable BoxScope.() -> Unit,
) = Hero(modifier, isLit) {
    Box(Modifier.fillMaxWidth().height(if (isCramped) 140.dp else height), Alignment.Center, content = picture)
}

/** What a screen is about. */
@Composable
fun IconCard(icon: Int, scale: Float = 1f) = PictureCard {
    Surface(Modifier.size(92.dp).scale(scale), shape = RoundedCornerShape(30.dp), color = Cream) {
        Box(contentAlignment = Alignment.Center) {
            Icon(painterResource(icon), contentDescription = null, Modifier.size(46.dp), tint = Night)
        }
    }
}

/** The Mac, above what you can do with it. */
@Composable
fun MacStage(isConnected: Boolean, modifier: Modifier = Modifier) =
    PictureCard(modifier, height = 148.dp, isLit = isConnected) {
        MacPicture(isConnected, Modifier.align(Alignment.BottomCenter), width = 188.dp)
    }
