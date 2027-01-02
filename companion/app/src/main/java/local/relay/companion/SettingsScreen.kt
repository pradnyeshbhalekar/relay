package local.relay.companion

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp

@Composable
fun SettingsScreen(phone: PhoneState, actions: Actions) {
    var isUnpairing by rememberSaveable { mutableStateOf(false) }
    Page {
        Column(Modifier.fillMaxWidth()) {
            BackBar("Settings") { actions.show(Place.HOME) }
            Group("Mac") {
                // Notification access has its own page.
                val dot = if (phone.isConnected) Connected else Searching
                Item("Status", if (phone.hasAccess) phone.status else "Not connected", dot = dot)
                Line()
                Item(
                    "Scan a new code", null, hint = if (phone.hasAccess) null else "Turn on notification access first.",
                    opens = phone.hasAccess, onClick = { actions.show(Place.PAIRING) }.takeIf { phone.hasAccess })
                Line()
                Item("Unpair this Mac", null) { isUnpairing = true }
            }
            Group("This phone") {
                Item(
                    "Permissions", phone.permissionsOff.let { if (it == 0) "All on" else "$it off" },
                    isToDo = phone.permissionsOff > 0, opens = true) { actions.show(Place.PERMISSIONS) }
                Line()
                Item(
                    "Quick Settings button", if (phone.hasTile) "Added" else "Add", isToDo = !phone.hasTile,
                    hint = "Sends the text you copied, from any app.",
                    onClick = actions.addTile.takeIf { !phone.hasTile })
            }
            Group("About") { About() }
        }
    }
    if (isUnpairing) {
        Ask(
            "Unpair this Mac?", "Your Mac will disconnect. To connect again, scan a new code on it.", "Unpair", "Keep paired",
            close = { isUnpairing = false }) { isUnpairing = false; actions.unpair() }
    }
}

@Composable
private fun About() {
    val colors = MaterialTheme.colorScheme
    val context = LocalContext.current
    val version = remember {
        runCatching { context.packageManager.getPackageInfo(context.packageName, 0).versionName }.getOrNull().orEmpty()
    }
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp).semantics(mergeDescendants = true) {},
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Image(painterResource(R.drawable.logo), contentDescription = null, Modifier.size(54.dp, 32.dp))
        Column {
            Text("Relay", color = colors.onSurface, style = MaterialTheme.typography.titleMedium)
            Text("Version $version", color = colors.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
        }
    }
}
