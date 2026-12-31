package local.relay.companion

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp

@Composable
fun SettingsScreen(phone: PhoneState, isPairing: Boolean, actions: Actions) {
    val colors = MaterialTheme.colorScheme
    var isUnpairing by rememberSaveable { mutableStateOf(false) }

    @Composable
    fun Permission(title: String, step: Step) {
        val isOn = phone.isOn(step)
        // Notification access can also be turned off in the settings it opens.
        val canOpen = !isOn || step == Step.ACCESS
        Item(title, if (isOn) "On" else "Off. Tap to turn on.", isOn, { actions.fix(step) }.takeIf { canOpen })
    }

    Page {
        Row(verticalAlignment = Alignment.CenterVertically) {
            IconButton(onClick = { actions.showSettings(false) }, Modifier.offset(x = (-12).dp)) {
                Icon(painterResource(R.drawable.ic_back), "Back", tint = colors.onBackground)
            }
            Text(
                "Settings", Modifier.semantics { heading() },
                color = colors.onBackground, style = MaterialTheme.typography.headlineMedium)
        }
        Spacer(Modifier.height(16.dp))
        Permission("Notification access", Step.ACCESS)
        Permission("Run in the background", Step.BACKGROUND)
        Permission("Calls and contacts", Step.CALLS)
        Permission("Texts", Step.TEXTS)
        Permission("Links and Ring my phone", Step.ALERTS)
        Item(
            "Call controls",
            if (phone.hasCallControl) "On"
            else "Off. Connect a USB cable to your Mac once and click Allow calls there.",
            phone.hasCallControl, onClick = null)
        HorizontalDivider(Modifier.padding(vertical = 12.dp))
        Item(
            "Scan a new code",
            when {
                isPairing -> "Pairing…"
                !phone.hasAccess -> "Turn on notification access first."
                else -> null
            },
            onClick = { actions.fix(Step.SCAN) }.takeIf { phone.hasAccess && !isPairing })
        Item("Unpair this Mac", null) { isUnpairing = true }
    }
    if (isUnpairing) {
        AlertDialog(
            onDismissRequest = { isUnpairing = false },
            text = { Text("Your Mac will disconnect. To connect again, scan a new code on it.") },
            dismissButton = { TextButton(onClick = { isUnpairing = false }) { Text("Keep paired") } },
            confirmButton = {
                TextButton(onClick = { isUnpairing = false; actions.unpair() }) { Text("Unpair") }
            },
        )
    }
}

/** A row that can only be tapped if there's something to do. */
@Composable
private fun Item(title: String, detail: String?, isOn: Boolean = false, onClick: (() -> Unit)?) {
    ListItem(
        headlineContent = { Text(title) },
        supportingContent = detail?.let { { Text(it) } },
        trailingContent = if (!isOn) null else {
            { Icon(painterResource(R.drawable.ic_check), null, tint = MaterialTheme.colorScheme.primary) }
        },
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
        modifier = if (onClick == null) Modifier.semantics(mergeDescendants = true) {}
            else Modifier.clickable(role = Role.Button, onClick = onClick),
    )
}
