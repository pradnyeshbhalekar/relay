package local.relay.companion

import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.Spring
import androidx.compose.animation.core.spring
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.scale
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.StrokeJoin
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.drawscope.scale
import androidx.compose.ui.graphics.drawscope.translate
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay

/** How to scan the Mac's code, and how it went. The last step of the setup, and also opened from Settings. */
@Composable
fun PairScreen(phone: PhoneState, pairing: PairState, actions: Actions) {
    if (pairing == PairState.Done) return Paired(actions.finishPairing)
    // Keeps its place while the phone is still being set up.
    val isFirst = !phone.isPaired
    Page {
        if (isFirst) StepCount(Step.SCAN) else BackBar("Pair with a Mac") { actions.show(Place.SETTINGS) }
        Column(
            Modifier.fillMaxWidth().padding(vertical = 24.dp), horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            ScanPicture()
            // Read out by TalkBack when it changes.
            Crossfade(
                pairing as? PairState.Failed,
                Modifier.padding(top = 32.dp).semantics(mergeDescendants = false) { liveRegion = LiveRegionMode.Polite },
            ) { failed ->
                if (failed != null) Headline("That didn't work", failed.problem) else Column(
                    horizontalAlignment = Alignment.CenterHorizontally,
                ) {
                    Headline("Connect your Mac", null)
                    Column(
                        Modifier.padding(top = 20.dp).widthIn(max = 360.dp),
                        verticalArrangement = Arrangement.spacedBy(14.dp),
                    ) {
                        Guide(1, "Put both on the same Wi-Fi.")
                        Guide(2, if (isFirst) "On your Mac, open Relay and click Pair phone."
                            else "On your Mac, open Relay's settings and click Pair phone or Pair again.")
                        Guide(3, "Scan the code it shows.")
                    }
                }
            }
        }
        Column(Modifier.fillMaxWidth()) {
            if (pairing == PairState.Working) {
                Row(
                    Modifier.fillMaxWidth().height(52.dp).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
                    horizontalArrangement = Arrangement.spacedBy(12.dp, Alignment.CenterHorizontally),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    CircularProgressIndicator(Modifier.size(22.dp), color = Brand, strokeWidth = 2.5.dp)
                    Text("Pairing…", color = MaterialTheme.colorScheme.onBackground, style = MaterialTheme.typography.titleMedium)
                }
            } else {
                MainButton(
                    when (pairing) {
                        PairState.Scanning -> "Opening the camera…"
                        is PairState.Failed -> "Scan again"
                        else -> "Scan the code"
                    },
                    Modifier.fillMaxWidth(), isEnabled = pairing != PairState.Scanning) { actions.fix(Step.SCAN) }
            }
            // The same as on the other steps.
            if (isFirst) Spacer(Modifier.height(56.dp))
        }
    }
}

@Composable
private fun Guide(number: Int, text: String) {
    val colors = MaterialTheme.colorScheme
    Row(
        Modifier.semantics(mergeDescendants = true) {}, horizontalArrangement = Arrangement.spacedBy(14.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(Modifier.background(colors.secondaryContainer, CircleShape).size(if (isTextLarge) 44.dp else 28.dp), Alignment.Center) {
            Text("$number", color = colors.onSecondaryContainer, style = MaterialTheme.typography.titleSmall)
        }
        Text(text, Modifier.weight(1f), color = colors.onSurfaceVariant, style = MaterialTheme.typography.bodyLarge)
    }
}

/** For a moment, before the home screen. */
@Composable
private fun Paired(finish: () -> Unit) {
    // Compose makes this instant when animations are turned off in the phone's settings.
    val size = remember { Animatable(0.4f) }
    LaunchedEffect(Unit) {
        size.animateTo(1f, spring(dampingRatio = Spring.DampingRatioMediumBouncy, stiffness = Spring.StiffnessMediumLow))
    }
    LaunchedEffect(Unit) { delay(1_700); finish() }
    Page {
        Spacer(Modifier)
        Column(Modifier.fillMaxWidth(), horizontalAlignment = Alignment.CenterHorizontally) {
            Box(Modifier.scale(size.value).background(Brand, CircleShape).size(96.dp), Alignment.Center) {
                Icon(painterResource(R.drawable.ic_check), contentDescription = null, Modifier.size(56.dp), tint = Color.White)
            }
            Headline(
                "Paired", "Your phone and your Mac know each other now.",
                Modifier.padding(top = 28.dp).semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite })
        }
        Spacer(Modifier)
    }
}

/** The Mac with a code on its screen, and the phone that looks at it. */
@Composable
private fun ScanPicture() = Canvas(Modifier.size(264.dp, 176.dp)) {
    // Drawn on a grid of 264 by 176.
    scale(size.width / 264f, pivot = Offset.Zero) {
        scale(1.15f, pivot = Offset.Zero) { mac(Color(0xFF2A2C31)) }
        fun box(color: Color, x: Float, y: Float, width: Float, height: Float, corner: Float) =
            drawRoundRect(color, Offset(x, y), Size(width, height), CornerRadius(corner))
        box(Color.White, 76f, 27f, 70f, 70f, 7f)
        translate(83f, 34f) { code(56f) }
        // The phone.
        box(Color(0xFF8A8D93), 176f, 44f, 76f, 130f, 15f)
        box(Color(0xFF17181A), 177.5f, 45.5f, 73f, 127f, 13.5f)
        box(Color(0xFF2A2C31), 181f, 49f, 66f, 120f, 10.5f)
        box(Color.White, 197f, 92f, 34f, 34f, 3.5f)
        translate(200.5f, 95.5f) { code(27f) }
        corners(Brand, 190f, 85f, 48f)
    }
}

/** What a code looks like. It says nothing. */
private fun DrawScope.code(side: Float) {
    val dot = side / 11
    val ink = Color(0xFF17181A)
    listOf(
        "###.#.#.###", "#.#..##.#.#", "###.#...###", "....##.#...", "#.##..##.#.", ".#..#.#..##",
        "#.#.##..#.#", "...#..#.##.", "###..#.#..#", "#.#.##..#.#", "###.#.##.##",
    ).forEachIndexed { y, row ->
        row.forEachIndexed { x, it ->
            // A little larger, so that there are no lines between them.
            if (it == '#') drawRect(ink, Offset(x * dot, y * dot), Size(dot + 0.15f, dot + 0.15f))
        }
    }
}

private fun DrawScope.corners(color: Color, x: Float, y: Float, side: Float) {
    val arm = side * 0.24f
    val path = Path()
    for ((cornerX, toX) in listOf(x to arm, x + side to -arm)) {
        for ((cornerY, toY) in listOf(y to arm, y + side to -arm)) {
            path.moveTo(cornerX, cornerY + toY)
            path.lineTo(cornerX, cornerY)
            path.lineTo(cornerX + toX, cornerY)
        }
    }
    drawPath(path, color, style = Stroke(3.5f, cap = StrokeCap.Round, join = StrokeJoin.Round))
}
