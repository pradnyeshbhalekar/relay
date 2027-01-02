package local.relay.companion

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.text.selection.SelectionContainer
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp

/** What a scanned code says, and what you can do with it. Nothing happens until you choose. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun CodeSheet(code: String, isConnected: Boolean, actions: Actions) {
    val colors = MaterialTheme.colorScheme
    val type = MaterialTheme.typography
    // The same rules as the Mac has for a link.
    val link = code.trim().takeIf { text -> text.none { it.isWhitespace() } && Alerts.webLink(text) != null }
    // It holds a secret, so it isn't shown.
    val isRelay = code.startsWith("relay-pair:")
    ModalBottomSheet(
        onDismissRequest = actions.closeCode, sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = colors.surfaceContainerHigh,
    ) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = 24.dp, end = 24.dp, bottom = 16.dp),
        ) {
            Text(
                when { isRelay -> "Pair with this Mac?"; link != null -> "Web link"; else -> "Text" },
                Modifier.semantics { heading() }, color = colors.onSurface, style = type.headlineSmall)
            if (isRelay) {
                Text(
                    "This is a pairing code from Relay. This phone is already paired, and it can only be paired with one " +
                        "Mac at a time.",
                    Modifier.padding(top = 8.dp, bottom = 24.dp), color = colors.onSurfaceVariant, style = type.bodyLarge)
                MainButton("Pair", Modifier.fillMaxWidth()) { actions.pairWith(code) }
                Other("Keep the current Mac", isEnabled = true, actions.closeCode)
                return@Column
            }
            Surface(
                Modifier.padding(top = 16.dp, bottom = 24.dp).fillMaxWidth(), shape = MaterialTheme.shapes.large,
                color = colors.surfaceContainerHighest,
            ) {
                SelectionContainer(Modifier.heightIn(max = 220.dp).verticalScroll(rememberScrollState()).padding(20.dp)) {
                    Text(code, color = colors.onSurface, style = type.bodyLarge)
                }
            }
            if (link != null) {
                MainButton("Open on Mac", Modifier.fillMaxWidth(), isConnected) { actions.openOnMac(link) }
                Other("Copy to Mac", isConnected) { actions.copyToMac(code) }
            } else {
                MainButton("Copy to Mac", Modifier.fillMaxWidth(), isConnected) { actions.copyToMac(code) }
            }
            if (!isConnected) {
                Text(
                    "Your Mac isn't connected", Modifier.padding(top = 12.dp),
                    color = colors.onSurfaceVariant, style = type.bodyMedium)
            }
        }
    }
}

@Composable
private fun Other(text: String, isEnabled: Boolean, onClick: () -> Unit) =
    TextButton(onClick, Modifier.fillMaxWidth().padding(top = 4.dp).heightIn(min = 52.dp), isEnabled) {
        Text(
            text, color = if (isEnabled) MaterialTheme.colorScheme.onSurface else Color.Unspecified,
            style = MaterialTheme.typography.titleMedium)
    }
