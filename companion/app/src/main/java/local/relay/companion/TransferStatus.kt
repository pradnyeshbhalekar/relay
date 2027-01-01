package local.relay.companion

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp

/** In a few words. Only says something was sent once the Mac has confirmed it. */
fun transferTitle(transfer: Transfer): String {
    val end = transfer.end
    val total = transfer.total
    return when {
        end == null && transfer.isCancelling -> "Cancelling…"
        end == null -> transfer.name ?: if (total == 1) "Getting the file ready…" else "Getting the files ready…"
        end.isCancelled -> "Cancelled"
        end.problem == null -> if (total == 1) "Sent" else "$total files sent"
        end.sent > 0 -> "Only ${end.sent} of $total files were sent"
        else -> if (total == 1) "The file wasn't sent" else "The files weren't sent"
    }
}

private val Transfer.End.detail get() = when {
    isCancelled -> when (sent) {
        0 -> "Nothing was sent"
        1 -> "1 file was already on your Mac"
        else -> "$sent files were already on your Mac"
    }
    else -> problem ?: "In Downloads on your Mac"
}

/** Such as "Beach.jpg, Invoice.pdf and 3 more". Null for a single file, which is named anyway while it's sent. */
fun transferNames(transfer: Transfer): String? {
    val names = transfer.names.take(2)
    if (transfer.total < 2 || names.isEmpty()) return null
    val more = transfer.total - names.size
    return if (more > 0) "${names.joinToString()} and $more more" else names.joinToString(" and ")
}

/** The file on its way and how far it is, and then how it went. On the home screen and in the Share menu. */
@Composable
fun TransferStatus(transfer: Transfer, cancel: () -> Unit, retry: () -> Unit, modifier: Modifier = Modifier) {
    val colors = MaterialTheme.colorScheme
    val type = MaterialTheme.typography
    val end = transfer.end
    Column(modifier.fillMaxWidth()) {
        // TalkBack reads this part out when it changes, but not every percent.
        Row(
            Modifier.fillMaxWidth().semantics(mergeDescendants = true) { liveRegion = LiveRegionMode.Polite },
            verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            if (end != null && !end.isCancelled) {
                val isFine = end.problem == null
                Icon(
                    painterResource(if (isFine) R.drawable.ic_check else R.drawable.ic_attention), null,
                    Modifier.size(24.dp), tint = if (isFine) colors.primary else colors.error)
            }
            Column(Modifier.weight(1f)) {
                Text(
                    transferTitle(transfer), color = colors.onSurface, style = type.bodyLarge,
                    maxLines = if (end == null) 1 else 3, overflow = TextOverflow.MiddleEllipsis)
                if (end != null) Text(end.detail, color = colors.onSurfaceVariant, style = type.bodyMedium)
            }
            if (end == null && transfer.total > 1) {
                Text("${transfer.current + 1} of ${transfer.total}", color = colors.onSurfaceVariant, style = type.bodyMedium)
            }
        }
        val isMoving = end == null
        if (isMoving) Bar(transfer.progress)
        if (isMoving || end?.canRetry == true) {
            Row(Modifier.heightIn(min = 48.dp), verticalAlignment = Alignment.CenterVertically) {
                Text(
                    transfer.progress?.takeIf { isMoving }?.let { "${(it * 100).toInt()}%" }.orEmpty(),
                    Modifier.weight(1f), color = colors.onSurfaceVariant, style = type.bodyMedium)
                // Moved so that the word itself lines up with the edge.
                TextButton(
                    onClick = if (isMoving) cancel else retry, Modifier.offset(x = 12.dp),
                    enabled = !transfer.isCancelling,
                ) { Text(if (isMoving) "Cancel" else "Try again") }
            }
        } else {
            // The button has this much room around it.
            Spacer(Modifier.height(12.dp))
        }
    }
}

/** It moves back and forth while the size is unknown. */
@Composable
private fun Bar(progress: Float?) {
    val colors = MaterialTheme.colorScheme
    val place = Modifier.padding(top = 12.dp).fillMaxWidth()
    if (progress == null) {
        LinearProgressIndicator(place, color = Brand, trackColor = colors.surfaceContainerHighest)
    } else {
        LinearProgressIndicator(
            { progress }, place, color = Brand, trackColor = colors.surfaceContainerHighest, drawStopIndicator = {})
    }
}
