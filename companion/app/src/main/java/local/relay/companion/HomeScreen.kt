package local.relay.companion

import android.content.Context
import android.text.format.DateFormat
import android.text.format.DateUtils
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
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
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import java.util.Date
import java.util.Locale

@Composable
fun HomeScreen(phone: PhoneState, sending: Sending, actions: Actions) {
    val colors = MaterialTheme.colorScheme
    Page {
        Row(verticalAlignment = Alignment.CenterVertically) {
            Text(
                "Relay", Modifier.weight(1f).semantics { heading() },
                color = colors.onBackground, fontWeight = FontWeight.SemiBold,
                style = MaterialTheme.typography.headlineMedium)
            // Moved so that the icon itself lines up with the edge of the card.
            IconButton(onClick = { actions.showSettings(true) }, Modifier.offset(x = 12.dp)) {
                Icon(painterResource(R.drawable.ic_settings), "Settings", tint = colors.onSurfaceVariant)
            }
        }
        Spacer(Modifier.height(16.dp))
        if (phone.hasAccess) {
            LinkCard(phone)
            if (!phone.hasCallControl) {
                Spacer(Modifier.height(12.dp))
                Problem(
                    "One more step for calls",
                    "Connect a USB cable to your Mac once and click Allow calls there.")
            }
        } else {
            Problem("Notification access is off", "Relay can't connect to your Mac without it.") {
                Spacer(Modifier.height(20.dp))
                MainButton("Turn on") { actions.fix(Step.ACCESS) }
            }
        }
        Spacer(Modifier.height(12.dp))
        Tiles(phone, sending, actions)
        SendStatus(sending)
        RecentList(phone.recent, actions.clearRecent)
    }
}

/** Something that has to be fixed before everything works. */
@Composable
private fun Problem(title: String, detail: String, action: @Composable ColumnScope.() -> Unit = {}) {
    val colors = MaterialTheme.colorScheme
    Surface(
        Modifier.fillMaxWidth(), shape = MaterialTheme.shapes.extraLarge,
        color = colors.tertiaryContainer, contentColor = colors.onTertiaryContainer,
    ) {
        Column(Modifier.padding(24.dp)) {
            Icon(painterResource(R.drawable.ic_attention), contentDescription = null, Modifier.size(28.dp))
            Column(Modifier.semantics(mergeDescendants = true) {}) {
                Text(title, Modifier.padding(top = 12.dp), style = MaterialTheme.typography.titleLarge)
                Text(detail, Modifier.padding(top = 4.dp), style = MaterialTheme.typography.bodyLarge)
            }
            action()
        }
    }
}

@Composable
private fun Tiles(phone: PhoneState, sending: Sending, actions: Actions) {
    val canSend = phone.isConnected && sending !is Sending.Busy
    val isRinging = phone.mac?.isRinging == true
    val tiles = listOf<@Composable (Modifier) -> Unit>(
        { Tile("Photos", "Send photos or videos", R.drawable.ic_photos, TileColors.PHOTOS, canSend, it, actions.sendPhotos) },
        { Tile("Files", "Send files", R.drawable.ic_file, TileColors.FILES, canSend, it, actions.sendFiles) },
        { Tile("Clipboard", "Send copied text", R.drawable.ic_clipboard, TileColors.CLIPBOARD, canSend, it, actions.sendClipboard) },
        {
            Tile(
                if (isRinging) "Stop ringing" else "Ring Mac", if (isRinging) "Stop ringing your Mac" else "Ring your Mac",
                if (isRinging) R.drawable.ic_stop else R.drawable.ic_ring,
                if (isRinging) TileColors.RINGING else TileColors.RING,
                // Older versions of Relay on the Mac can't ring.
                phone.isConnected && phone.mac?.canRing == true, it) { actions.ringMac(!isRinging) }
        },
    )
    // Large text needs the full width.
    val columns = if (LocalDensity.current.fontScale > 1.3f) 1 else 2
    Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
        tiles.chunked(columns).forEach { row ->
            Row(Modifier.height(IntrinsicSize.Min), horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                row.forEach { tile -> tile(Modifier.weight(1f).fillMaxHeight()) }
            }
        }
    }
}

@Composable
private fun Tile(
    title: String, label: String, icon: Int, colors: TileColors, isEnabled: Boolean, modifier: Modifier, onClick: () -> Unit,
) {
    val scheme = MaterialTheme.colorScheme
    val (background, text) = colors.now()
    Surface(
        onClick = onClick, enabled = isEnabled,
        // TalkBack reads the longer one.
        modifier = modifier.heightIn(min = 96.dp).semantics { role = Role.Button; contentDescription = label },
        shape = RoundedCornerShape(26.dp),
        color = if (isEnabled) background else scheme.surfaceContainerHighest,
        contentColor = if (isEnabled) text else scheme.onSurfaceVariant,
    ) {
        Column(Modifier.padding(16.dp), verticalArrangement = Arrangement.SpaceBetween) {
            Icon(painterResource(icon), contentDescription = null, Modifier.size(26.dp))
            Text(title, Modifier.padding(top = 12.dp), style = MaterialTheme.typography.titleMedium)
        }
    }
}

/** Only says something was sent once the Mac has confirmed it. TalkBack reads it out when it changes. */
@Composable
private fun SendStatus(sending: Sending) {
    val colors = MaterialTheme.colorScheme
    val space = Modifier.padding(end = 12.dp).size(24.dp)
    val message = when (sending) {
        Sending.Nothing -> null
        is Sending.Busy -> sending.message
        is Sending.Finished -> sending.message
    }
    // Always there, because TalkBack only notices changes inside something it already knows.
    Row(
        Modifier.fillMaxWidth().semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (message != null) {
            Spacer(Modifier.height(56.dp))
            when {
                sending is Sending.Busy -> CircularProgressIndicator(space, strokeWidth = 3.dp)
                sending is Sending.Finished && sending.isDone ->
                    Icon(painterResource(R.drawable.ic_check), null, space, tint = colors.primary)
                else -> Icon(painterResource(R.drawable.ic_attention), null, space, tint = colors.error)
            }
            Text(message, color = colors.onBackground, style = MaterialTheme.typography.bodyLarge)
        }
    }
}

@Composable
private fun RecentList(items: List<Recent.Item>, clear: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    Row(Modifier.padding(top = 12.dp).heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
        Text(
            "Recent", Modifier.weight(1f).semantics { heading() },
            color = colors.onBackground, fontWeight = FontWeight.SemiBold, style = MaterialTheme.typography.titleMedium)
        if (items.isNotEmpty()) {
            TextButton(onClick = clear, Modifier.semantics { contentDescription = "Clear recent" }) { Text("Clear") }
        }
    }
    if (items.isEmpty()) {
        Text(
            "Files and copied text show up here once they've arrived.",
            color = colors.onSurfaceVariant, style = MaterialTheme.typography.bodyLarge)
        return
    }
    Surface(
        Modifier.fillMaxWidth(), shape = RoundedCornerShape(26.dp),
        color = colors.surfaceContainer, contentColor = colors.onSurface,
    ) {
        Column(Modifier.padding(horizontal = 16.dp, vertical = 6.dp)) { items.forEach { RecentRow(it) } }
    }
}

@Composable
private fun RecentRow(item: Recent.Item) {
    val colors = MaterialTheme.colorScheme
    Row(
        Modifier.fillMaxWidth().padding(vertical = 10.dp).semantics(mergeDescendants = true) {},
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(Modifier.size(40.dp).clip(CircleShape).background(colors.primaryContainer), contentAlignment = Alignment.Center) {
            Icon(
                painterResource(if (item.isFromMac) R.drawable.ic_received else R.drawable.ic_sent),
                contentDescription = null, Modifier.size(20.dp), tint = colors.onPrimaryContainer)
        }
        Column(Modifier.weight(1f)) {
            Text(
                item.file ?: "Copied text", maxLines = 1, overflow = TextOverflow.MiddleEllipsis,
                style = MaterialTheme.typography.titleMedium)
            Text(
                if (item.isFromMac) "From your Mac" else "Sent to your Mac",
                color = colors.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
        }
        Text(
            item.shortTime(LocalContext.current), color = colors.onSurfaceVariant,
            style = MaterialTheme.typography.bodyMedium)
    }
}

/** The time today, and the day before that. */
private fun Recent.Item.shortTime(context: Context): String =
    if (DateUtils.isToday(time)) DateFormat.getTimeFormat(context).format(Date(time))
    else DateFormat.format(DateFormat.getBestDateTimePattern(Locale.getDefault(), "d MMM"), time).toString()
