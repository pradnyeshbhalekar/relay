package local.relay.companion

import android.content.Context
import android.text.format.DateFormat
import android.text.format.DateUtils
import androidx.compose.foundation.Image
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.IntrinsicSize
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.util.Date
import java.util.Locale

/** The Mac and whether it's connected, what you can do with it, and what went back and forth. */
@Composable
fun HomeScreen(phone: PhoneState, sending: Sending, transfer: Transfer?, actions: Actions) = Page {
    val colors = MaterialTheme.colorScheme
    Column(Modifier.fillMaxWidth()) {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Image(painterResource(R.drawable.logo), contentDescription = null, Modifier.width(36.dp))
            Text(
                "Relay", Modifier.padding(start = 10.dp).weight(1f).semantics { heading() },
                color = colors.onBackground, style = MaterialTheme.typography.titleLarge)
            // Moved so that the icon itself lines up with the edge of the page.
            IconButton(onClick = { actions.show(Place.SETTINGS) }, Modifier.offset(x = 12.dp)) {
                Icon(painterResource(R.drawable.ic_settings), "Settings", tint = colors.onSurfaceVariant)
            }
        }
        Status(phone, actions)
        QuickActions(phone, sending, actions)
        if (transfer != null) {
            Surface(
                Modifier.padding(top = 12.dp).fillMaxWidth(), shape = MaterialTheme.shapes.large,
                color = colors.surfaceContainer,
            ) {
                TransferStatus(
                    transfer, actions.cancelFiles, actions.retryFiles,
                    Modifier.padding(start = 16.dp, top = 16.dp, end = 16.dp, bottom = 4.dp))
            }
        }
        Note(phone, sending, isShort = transfer != null)
        if (phone.recent.isNotEmpty()) RecentList(phone.recent, actions)
    }
    if (phone.recent.isEmpty()) {
        // In the middle of what's left.
        NothingYet()
        Spacer(Modifier)
    }
}

@Composable
private fun Status(phone: PhoneState, actions: Actions) {
    val colors = MaterialTheme.colorScheme
    val type = MaterialTheme.typography
    Surface(Modifier.padding(top = 8.dp).fillMaxWidth(), shape = MaterialTheme.shapes.large, color = colors.surfaceContainer) {
        Column {
            Column(Modifier.padding(16.dp)) {
                // Read out by TalkBack when it changes.
                Row(
                    Modifier.semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
                    verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp),
                ) {
                    MacPicture(phone.isConnected, width = if (isTextLarge) 72.dp else 104.dp)
                    Column(Modifier.weight(1f)) {
                        Text(phone.status, color = colors.onSurface, style = type.titleLarge)
                        phone.statusDetail?.let {
                            Text(it, Modifier.padding(top = 2.dp), color = colors.onSurfaceVariant, style = type.bodyMedium)
                        }
                    }
                }
                if (!phone.hasAccess) {
                    MainButton("Turn on", Modifier.padding(top = 16.dp).fillMaxWidth()) { actions.fix(Step.ACCESS) }
                }
            }
            // Older versions of Relay on the Mac don't have them.
            if (phone.isConnected && phone.mac?.hasControls == true) ControlsRow { actions.show(Place.CONTROLS) }
        }
    }
}

@Composable
private fun ControlsRow(open: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    Line()
    Row(
        Modifier.fillMaxWidth().clickable(role = Role.Button, onClick = open).heightIn(min = 52.dp)
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Icon(painterResource(R.drawable.ic_play_pause), contentDescription = null, Modifier.size(24.dp), tint = colors.primary)
        Text("Mac controls", Modifier.weight(1f), color = colors.onSurface, style = MaterialTheme.typography.bodyLarge)
        Icon(painterResource(R.drawable.ic_next), contentDescription = null, Modifier.size(20.dp), tint = colors.onSurfaceVariant)
    }
}

private val PhoneState.statusDetail get() = when {
    !hasAccess -> "Relay can't connect to your Mac without it."
    !isConnected -> "Is Relay open there, and are both on the same Wi-Fi or online?"
    mac == null -> null
    mac.battery == null -> mac.name
    mac.isCharging -> "${mac.name}\n${mac.battery}%, charging"
    else -> "${mac.name}\n${mac.battery}% battery"
}

@Composable
private fun QuickActions(phone: PhoneState, sending: Sending, actions: Actions) {
    val canSendFiles = phone.isConnected && !phone.isAway
    val isRinging = phone.mac?.isRinging == true
    val tiles = listOf<@Composable (Modifier) -> Unit>(
        { Tile("Send photos", R.drawable.ic_photos, canSendFiles, it, onClick = actions.sendPhotos) },
        { Tile("Send files", R.drawable.ic_file, canSendFiles, it, onClick = actions.sendFiles) },
        { Tile("Scan document", R.drawable.ic_document, canSendFiles, it, onClick = actions.scanDocument) },
        // Useful without the Mac too, because it shows what the code says.
        { Tile("Scan QR code", R.drawable.ic_qr, true, it, onClick = actions.scanCode) },
        {
            Tile(
                "Copy to Mac", R.drawable.ic_clipboard, phone.isConnected && sending !is Sending.Busy, it,
                onClick = actions.sendClipboard)
        },
        {
            Tile(
                if (isRinging) "Stop ringing" else "Ring Mac", if (isRinging) R.drawable.ic_stop else R.drawable.ic_ring,
                // Older versions of Relay on the Mac can't ring.
                phone.isConnected && phone.mac?.canRing == true, it, isMain = isRinging) { actions.ringMac(!isRinging) }
        },
    )
    Column(Modifier.padding(top = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        tiles.chunked(2).forEach { row ->
            Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                row.forEach { tile -> tile(Modifier.weight(1f).fillMaxHeight()) }
            }
        }
    }
}

/** Grey, except for the one that has to stand out. */
@Composable
private fun Tile(
    title: String, icon: Int, isEnabled: Boolean, modifier: Modifier, isMain: Boolean = false, onClick: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    val faded = colors.onSurface.copy(alpha = 0.38f)
    Surface(
        onClick = onClick, enabled = isEnabled, modifier = modifier.heightIn(min = 84.dp).semantics { role = Role.Button },
        shape = MaterialTheme.shapes.large, color = if (isMain) Brand else colors.surfaceContainer,
    ) {
        Column(Modifier.padding(horizontal = 16.dp, vertical = 14.dp), verticalArrangement = Arrangement.SpaceBetween) {
            Icon(
                painterResource(icon), contentDescription = null, Modifier.size(24.dp),
                tint = if (!isEnabled) faded else if (isMain) Color.White else colors.primary)
            Text(
                title, Modifier.padding(top = 10.dp), style = MaterialTheme.typography.bodyLarge,
                color = if (!isEnabled) faded else if (isMain) Color.White else colors.onSurface)
        }
    }
}

/**
 * A quiet line below the buttons: how copying went, or else what doesn't work right now, unless it [isShort] of
 * room. TalkBack reads it out when it changes.
 */
@Composable
private fun Note(phone: PhoneState, sending: Sending, isShort: Boolean) {
    val colors = MaterialTheme.colorScheme
    val isProblem = sending is Sending.Finished && !sending.isDone
    val message = when (sending) {
        is Sending.Busy -> sending.message
        is Sending.Finished -> sending.message
        Sending.Nothing -> when {
            !phone.isConnected || isShort -> null
            phone.isAway -> Outbox.HOME_ONLY
            !phone.hasCallControl -> "To control calls from your Mac, connect a USB cable once and click Allow calls there."
            else -> null
        }
    }
    // Always there, because TalkBack only notices changes inside something it already knows.
    Row(
        Modifier.fillMaxWidth().padding(top = if (message == null) 0.dp else 12.dp)
            .semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        if (message == null) return@Row
        val space = Modifier.size(18.dp)
        when {
            sending is Sending.Busy -> CircularProgressIndicator(space, strokeWidth = 2.dp)
            isProblem -> Icon(painterResource(R.drawable.ic_attention), null, space, tint = colors.error)
            sending is Sending.Finished -> Icon(painterResource(R.drawable.ic_check), null, space, tint = colors.primary)
        }
        Text(
            message, Modifier.weight(1f),
            color = if (isProblem) colors.error else colors.onSurfaceVariant,
            style = MaterialTheme.typography.bodyMedium)
    }
}

@Composable
private fun NothingYet() {
    val colors = MaterialTheme.colorScheme
    Column(
        Modifier.fillMaxWidth().padding(vertical = 24.dp).semantics(mergeDescendants = true) {},
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text("Nothing sent yet", color = colors.onBackground, style = MaterialTheme.typography.titleSmall)
        Text(
            "What you send and receive shows up here.", Modifier.padding(top = 4.dp), color = colors.onSurfaceVariant,
            textAlign = TextAlign.Center, style = MaterialTheme.typography.bodyMedium)
    }
}

@Composable
private fun RecentList(items: List<Recent.Item>, actions: Actions) {
    val colors = MaterialTheme.colorScheme
    Column(Modifier.fillMaxWidth().padding(top = 8.dp)) {
        Row(Modifier.heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
            Text(
                "Recent", Modifier.weight(1f).semantics { heading() },
                color = colors.onBackground, style = MaterialTheme.typography.titleSmall)
            // Moved so that the word itself lines up with the edge of the page.
            TextButton(onClick = actions.clearRecent, Modifier.offset(x = 12.dp).semantics { contentDescription = "Clear recent" }) {
                Text("Clear", color = colors.onSurfaceVariant)
            }
        }
        items.forEach { RecentRow(it, actions.openRecent) }
    }
}

private val photos = setOf("jpg", "jpeg", "png", "gif", "webp", "heic", "heif", "mp4", "mov", "webm", "mkv")

private val Recent.Item.icon get() = when {
    file == null -> R.drawable.ic_clipboard
    file.substringAfterLast('.', "").lowercase() in photos -> R.drawable.ic_photos
    else -> R.drawable.ic_file
}

/** A file from the Mac can be opened. Relay doesn't keep where the others are. */
@Composable
private fun RecentRow(item: Recent.Item, open: (Recent.Item) -> Unit) {
    val colors = MaterialTheme.colorScheme
    val canOpen = item.place != null
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp)
            .then(
                if (canOpen) Modifier.clickable(onClickLabel = "Open", role = Role.Button) { open(item) }
                else Modifier.semantics(mergeDescendants = true) {})
            .padding(vertical = 6.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Icon(painterResource(item.icon), contentDescription = null, Modifier.size(22.dp), tint = colors.onSurfaceVariant)
        Column(Modifier.weight(1f)) {
            Text(
                item.file ?: "Copied text", color = colors.onBackground, maxLines = 1,
                overflow = TextOverflow.MiddleEllipsis, style = MaterialTheme.typography.bodyLarge)
            Text(
                "${if (item.isFromMac) "Received" else "Sent"} · ${item.shortTime(LocalContext.current)}",
                color = colors.onSurfaceVariant, maxLines = 1, style = MaterialTheme.typography.bodyMedium)
        }
        if (canOpen) Icon(
            painterResource(R.drawable.ic_next), contentDescription = null, Modifier.size(20.dp), tint = colors.onSurfaceVariant)
    }
}

/** The time today, and the day before that. */
private fun Recent.Item.shortTime(context: Context): String =
    if (DateUtils.isToday(time)) DateFormat.getTimeFormat(context).format(Date(time))
    else DateFormat.format(DateFormat.getBestDateTimePattern(Locale.getDefault(), "d MMM"), time).toString()
