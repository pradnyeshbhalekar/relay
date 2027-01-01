package local.relay.companion

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp

/** What Relay may do. Android keeps the switches, so a tap asks for one that's off, and leads to one that's on. */
@Composable
fun PermissionsScreen(phone: PhoneState, actions: Actions) {
    var turningOff by rememberSaveable { mutableStateOf<Step?>(null) }
    var isTurningOffFiles by rememberSaveable { mutableStateOf(false) }
    var isTurningOffQuiet by rememberSaveable { mutableStateOf(false) }
    var isTurningOffCallLog by rememberSaveable { mutableStateOf(false) }
    var isExplaining by rememberSaveable { mutableStateOf(false) }
    Page {
        Column(Modifier.fillMaxWidth()) {
            BackBar("Permissions") { actions.show(Place.SETTINGS) }
            Group(null) {
                Step.permissions.forEach { step ->
                    val isOn = phone.isOn(step)
                    Item(
                        step.short, if (isOn) "On" else "Turn on", hint = step.use, icon = step.icon, isToDo = !isOn) {
                        if (isOn) turningOff = step else actions.fix(step)
                    }
                    Line()
                }
                Item(
                    "Recent calls", if (phone.hasCallLog) "On" else "Off", hint = "See who called on your Mac",
                    icon = R.drawable.ic_recent) {
                    if (phone.hasCallLog) isTurningOffCallLog = true else actions.changeCallLog()
                }
                Line()
                Item(
                    "Phone files", if (phone.hasFiles) "On" else "Off",
                    hint = "Look through them on your Mac, without changing any", icon = R.drawable.ic_folder) {
                    if (phone.hasFiles) isTurningOffFiles = true else actions.changeFiles()
                }
                Line()
                Item(
                    "Do Not Disturb", if (phone.hasQuiet) "On" else "Off", hint = "Silence this phone from your Mac",
                    icon = R.drawable.ic_quiet) {
                    if (phone.hasQuiet) isTurningOffQuiet = true else actions.changeQuiet()
                }
                Line()
                Item(
                    "Call controls", if (phone.hasCallControl) "On" else "Set up", hint = "Answer and hang up from your Mac",
                    icon = R.drawable.ic_usb, isToDo = !phone.hasCallControl) { isExplaining = true }
            }
            Text(
                "You can change these at any time. Android asks you, or opens its own settings.",
                Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
                color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
        }
    }
    turningOff?.let { step ->
        TurnOff(step.short, step.without, close = { turningOff = null }) { actions.change(step) }
    }
    if (isTurningOffCallLog) {
        TurnOff(
            "Recent calls", "Without it, your Mac can't show this phone's list of calls. It's under Permissions.",
            close = { isTurningOffCallLog = false }, actions.changeCallLog)
    }
    if (isTurningOffQuiet) {
        TurnOff(
            "Do Not Disturb access",
            "Without it, your Mac can't silence this phone. If Android won't let you turn it off, it comes with " +
                "notification access.",
            close = { isTurningOffQuiet = false }, actions.changeQuiet)
    }
    if (isTurningOffFiles) {
        TurnOff(
            "Phone files",
            "Without it, your Mac can't show this phone's files or its new pictures. Sending files still works.",
            close = { isTurningOffFiles = false }, actions.changeFiles)
    }
    if (isExplaining) {
        AlertDialog(
            onDismissRequest = { isExplaining = false },
            title = { Text("Call controls", style = MaterialTheme.typography.titleLarge) },
            text = {
                Text(
                    if (phone.hasCallControl)
                        "Your Mac turned this on over a USB cable. Android has no switch for it, so it stays on until you remove Relay."
                    else "Android has no switch for this. Connect this phone to your Mac with a USB cable once, and click " +
                        "Allow calls in Relay there.")
            },
            confirmButton = { TextButton(onClick = { isExplaining = false }) { Text("OK") } },
        )
    }
}

@Composable
private fun TurnOff(name: String, without: String, close: () -> Unit, openSettings: () -> Unit) = AlertDialog(
    onDismissRequest = close,
    title = {
        // Do Not Disturb keeps its capitals.
        val shown = if (name.startsWith("Do Not")) name else name.replaceFirstChar { it.lowercase() }
        Text("Turn off $shown?", style = MaterialTheme.typography.titleLarge)
    },
    text = { Text(without) },
    dismissButton = { TextButton(onClick = close) { Text("Keep it on") } },
    confirmButton = { TextButton(onClick = { close(); openSettings() }) { Text("Open settings") } },
)
