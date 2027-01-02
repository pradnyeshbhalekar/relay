package local.relay.companion

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleStartEffect
import kotlin.math.roundToInt

/** Plays, pauses, changes the volume and locks the Mac. Also works away from home. */
@Composable
fun ControlsScreen(phone: PhoneState, media: MacMedia?, problem: String?, actions: Actions) {
    // The Mac only keeps looking at what it plays in between these.
    LifecycleStartEffect(Unit) {
        MacControls.show(true)
        onStopOrDispose { MacControls.show(false) }
    }
    var isLocking by rememberSaveable { mutableStateOf(false) }
    val colors = MaterialTheme.colorScheme
    val isReady = phone.isConnected && phone.mac?.hasControls == true
    Page {
        Column(Modifier.fillMaxWidth().padding(bottom = 12.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            BackBar("Mac controls") { actions.show(Place.HOME) }
            MacStage(phone.isConnected, Modifier.padding(top = 10.dp))
            Playing(
                if (phone.isConnected) media?.title ?: phone.mac?.name.orEmpty() else phone.status,
                if (phone.isConnected) media?.artist else null)
            Buttons(media?.isPlaying, isReady)
            Volume(media, isReady)
            // Always there, because TalkBack only notices changes inside something it already knows.
            Text(
                problem ?: if (isReady && media != null && media.volume == null) "This Mac's speakers have no volume to change from here." else "",
                Modifier.fillMaxWidth().padding(start = 4.dp, top = 10.dp, end = 4.dp).semantics { liveRegion = LiveRegionMode.Polite },
                color = if (problem != null) colors.error else colors.onSurfaceVariant,
                style = MaterialTheme.typography.bodyMedium)
        }
        Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
            if (phone.isConnected && phone.mac?.touchpad != null) {
                Surface(shape = MaterialTheme.shapes.large, color = colors.surfaceContainer) {
                    Item(
                        "Touchpad", value = null, hint = "Move the pointer and type", icon = R.drawable.ic_touchpad,
                        opens = true) { actions.show(Place.TOUCHPAD) }
                }
            }
            FilledTonalButton(
                onClick = { isLocking = true }, Modifier.fillMaxWidth().heightIn(min = 58.dp), enabled = isReady,
                colors = ButtonDefaults.filledTonalButtonColors(
                    disabledContainerColor = colors.surfaceContainer, disabledContentColor = colors.onSurface.copy(alpha = 0.4f)),
            ) {
                Icon(painterResource(R.drawable.ic_lock), contentDescription = null, Modifier.padding(end = 10.dp).size(20.dp))
                Text("Lock Mac", style = MaterialTheme.typography.titleMedium)
            }
        }
    }
    if (isLocking) {
        Ask(
            "Lock your Mac now?", "You can only unlock it on the Mac itself.", "Lock", "Cancel",
            close = { isLocking = false }) { isLocking = false; MacControls.lock() }
    }
}

@Composable
private fun Playing(title: String, artist: String?) {
    val colors = MaterialTheme.colorScheme
    Column(Modifier.fillMaxWidth().padding(start = 4.dp, top = 22.dp, end = 4.dp).semantics(mergeDescendants = true) {}) {
        Text(
            title, color = colors.onBackground, maxLines = 2, overflow = TextOverflow.Ellipsis,
            style = MaterialTheme.typography.headlineMedium)
        // Keeps its line, so that the buttons don't move from one song to the next.
        Text(
            artist.orEmpty(), Modifier.padding(top = 4.dp), color = colors.onSurfaceVariant,
            maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodyLarge)
    }
}

/** They're as quiet as the tiles on the home screen while they're off. */
@Composable
private fun buttonColors(back: Color, front: Color) = IconButtonDefaults.filledIconButtonColors(
    back, front, MaterialTheme.colorScheme.surfaceContainer, MaterialTheme.colorScheme.onSurface.copy(alpha = 0.4f))

@Composable
private fun Buttons(isPlaying: Boolean?, isReady: Boolean) = Row(
    Modifier.fillMaxWidth().padding(top = 20.dp), horizontalArrangement = Arrangement.spacedBy(10.dp),
) {
    val colors = MaterialTheme.colorScheme
    val plain = buttonColors(colors.surfaceContainer, colors.onSurface)
    val size = Modifier.height(80.dp)
    FilledIconButton(MacControls::previous, size.weight(1f), isReady, CircleShape, plain) {
        Icon(painterResource(R.drawable.ic_skip_previous), "Previous", Modifier.size(32.dp))
    }
    FilledIconButton(
        MacControls::playPause, size.weight(1.5f), isReady, CircleShape,
        buttonColors(Brand, Color.White),
    ) {
        when (isPlaying) {
            true -> Icon(painterResource(R.drawable.ic_pause), "Pause", Modifier.size(42.dp))
            false -> Icon(painterResource(R.drawable.ic_play), "Play", Modifier.size(42.dp))
            null -> Icon(painterResource(R.drawable.ic_play_pause), "Play or pause", Modifier.size(42.dp))
        }
    }
    FilledIconButton(MacControls::next, size.weight(1f), isReady, CircleShape, plain) {
        Icon(painterResource(R.drawable.ic_skip_next), "Next", Modifier.size(32.dp))
    }
}

@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun Volume(media: MacMedia?, isReady: Boolean) {
    val colors = MaterialTheme.colorScheme
    val isMuted = media?.isMuted == true
    val isEnabled = isReady && media?.volume != null
    val look = SliderDefaults.colors(
        activeTrackColor = Brand, inactiveTrackColor = colors.onSurface.copy(alpha = 0.14f),
        disabledActiveTrackColor = colors.outline, disabledInactiveTrackColor = colors.onSurface.copy(alpha = 0.08f))
    /** Where your finger is, which the Mac can't change. */
    var dragged by remember { mutableStateOf<Float?>(null) }
    Row(
        Modifier.padding(top = 16.dp).fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        FilledIconButton(
            { MacControls.mute(!isMuted) }, Modifier.size(48.dp), isReady && media != null,
            colors = buttonColors(colors.surfaceContainer, colors.onSurface),
        ) {
            Icon(
                painterResource(if (isMuted) R.drawable.ic_muted else R.drawable.ic_volume), if (isMuted) "Unmute" else "Mute")
        }
        Slider(
            value = dragged ?: media?.volume?.toFloat() ?: 0f,
            onValueChange = {
                val isNew = it.roundToInt() != (dragged ?: media?.volume?.toFloat())?.roundToInt()
                dragged = it
                if (isNew) MacControls.setVolume(it.roundToInt())
            },
            onValueChangeFinished = { dragged = null },
            modifier = Modifier.weight(1f).semantics {
                contentDescription = "Volume"
                stateDescription = (dragged?.roundToInt() ?: media?.volume)?.let { "$it%" } ?: "Unavailable"
            },
            enabled = isEnabled, valueRange = 0f..100f,
            colors = look,
            thumb = { Box(Modifier.size(28.dp).background(if (isEnabled) Brand else colors.outline, CircleShape)) },
            track = {
                SliderDefaults.Track(
                    it, Modifier.height(12.dp), isEnabled, look, drawStopIndicator = null, thumbTrackGapSize = 0.dp,
                    trackInsideCornerSize = 0.dp)
            })
    }
}
