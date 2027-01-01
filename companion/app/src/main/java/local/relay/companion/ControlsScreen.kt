package local.relay.companion

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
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
import androidx.compose.ui.text.style.TextAlign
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
        BackBar("Mac controls") { actions.show(Place.HOME) }
        Column(Modifier.fillMaxWidth().padding(vertical = 24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
            MacPicture(phone.isConnected, width = if (isTextLarge) 144.dp else 192.dp)
            Playing(
                if (phone.isConnected) media?.title ?: phone.mac?.name.orEmpty() else phone.status,
                if (phone.isConnected) media?.artist else null)
            Buttons(media?.isPlaying, isReady)
            Volume(media, isReady)
            // Always there, because TalkBack only notices changes inside something it already knows.
            Text(
                problem ?: if (isReady && media != null && media.volume == null) "This Mac's speakers have no volume to change from here." else "",
                Modifier.padding(top = 8.dp).semantics { liveRegion = LiveRegionMode.Polite },
                color = if (problem != null) colors.error else colors.onSurfaceVariant,
                textAlign = TextAlign.Center, style = MaterialTheme.typography.bodyMedium)
        }
        Column(verticalArrangement = Arrangement.spacedBy(16.dp)) {
            if (phone.isConnected && phone.mac?.touchpad != null) {
                Surface(shape = MaterialTheme.shapes.large, color = colors.surfaceContainer) {
                    Item(
                        "Touchpad", value = null, hint = "Move the pointer and type", icon = R.drawable.ic_touchpad,
                        opens = true) { actions.show(Place.TOUCHPAD) }
                }
            }
            FilledTonalButton(onClick = { isLocking = true }, Modifier.fillMaxWidth().heightIn(min = 52.dp), enabled = isReady) {
                Icon(painterResource(R.drawable.ic_lock), contentDescription = null, Modifier.padding(end = 10.dp).size(20.dp))
                Text("Lock Mac", style = MaterialTheme.typography.titleMedium)
            }
        }
    }
    if (isLocking) {
        AlertDialog(
            onDismissRequest = { isLocking = false },
            title = { Text("Lock your Mac now?", style = MaterialTheme.typography.titleLarge) },
            text = { Text("You can only unlock it on the Mac itself.") },
            dismissButton = { TextButton(onClick = { isLocking = false }) { Text("Cancel") } },
            confirmButton = { TextButton(onClick = { isLocking = false; MacControls.lock() }) { Text("Lock") } },
        )
    }
}

@Composable
private fun Playing(title: String, artist: String?) {
    val colors = MaterialTheme.colorScheme
    Column(
        Modifier.padding(top = 24.dp).semantics(mergeDescendants = true) {},
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(
            title, color = colors.onBackground, textAlign = TextAlign.Center, maxLines = 2, overflow = TextOverflow.Ellipsis,
            style = MaterialTheme.typography.titleLarge)
        // Keeps its line, so that the buttons don't move from one song to the next.
        Text(
            artist.orEmpty(), Modifier.padding(top = 4.dp), color = colors.onSurfaceVariant, textAlign = TextAlign.Center,
            maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodyLarge)
    }
}

@Composable
private fun Buttons(isPlaying: Boolean?, isReady: Boolean) = Row(
    Modifier.padding(top = 20.dp), verticalAlignment = Alignment.CenterVertically,
    horizontalArrangement = Arrangement.spacedBy(20.dp),
) {
    val plain = IconButtonDefaults.iconButtonColors(contentColor = MaterialTheme.colorScheme.onBackground)
    IconButton(MacControls::previous, Modifier.size(56.dp), isReady, colors = plain) {
        Icon(painterResource(R.drawable.ic_skip_previous), "Previous", Modifier.size(30.dp))
    }
    FilledIconButton(
        MacControls::playPause, Modifier.size(76.dp), isReady,
        colors = IconButtonDefaults.filledIconButtonColors(containerColor = Brand, contentColor = Color.White),
    ) {
        when (isPlaying) {
            true -> Icon(painterResource(R.drawable.ic_pause), "Pause", Modifier.size(36.dp))
            false -> Icon(painterResource(R.drawable.ic_play), "Play", Modifier.size(36.dp))
            null -> Icon(painterResource(R.drawable.ic_play_pause), "Play or pause", Modifier.size(36.dp))
        }
    }
    IconButton(MacControls::next, Modifier.size(56.dp), isReady, colors = plain) {
        Icon(painterResource(R.drawable.ic_skip_next), "Next", Modifier.size(30.dp))
    }
}

@Composable
private fun Volume(media: MacMedia?, isReady: Boolean) {
    val colors = MaterialTheme.colorScheme
    val isMuted = media?.isMuted == true
    val isEnabled = isReady && media?.volume != null
    /** Where your finger is, which the Mac can't change. */
    var dragged by remember { mutableStateOf<Float?>(null) }
    Row(
        Modifier.padding(top = 20.dp).widthIn(max = 400.dp).fillMaxWidth(),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        IconButton({ MacControls.mute(!isMuted) }, enabled = isReady && media != null) {
            Icon(
                painterResource(if (isMuted) R.drawable.ic_muted else R.drawable.ic_volume), if (isMuted) "Unmute" else "Mute",
                tint = if (isReady && media != null) colors.onSurfaceVariant else colors.onSurface.copy(alpha = 0.38f))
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
            colors = SliderDefaults.colors(
                thumbColor = Brand, activeTrackColor = Brand, inactiveTrackColor = colors.surfaceContainerHighest))
    }
}
