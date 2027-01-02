package local.relay.companion

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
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
                }
                Item(
                    "Recent calls", if (phone.hasCallLog) "On" else "Off", hint = "See who called on your Mac",
                    icon = R.drawable.ic_recent) {
                    if (phone.hasCallLog) isTurningOffCallLog = true else actions.changeCallLog()
                }
                Item(
                    "Phone files", if (phone.hasFiles) "On" else "Off",
                    hint = "Look through them on your Mac, without changing any", icon = R.drawable.ic_folder) {
                    if (phone.hasFiles) isTurningOffFiles = true else actions.changeFiles()
                }
                Item(
                    "Do Not Disturb", if (phone.hasQuiet) "On" else "Off", hint = "Silence this phone from your Mac",
                    icon = R.drawable.ic_quiet) {
                    if (phone.hasQuiet) isTurningOffQuiet = true else actions.changeQuiet()
                }
                Item(
                    "Call controls", if (phone.hasCallControl) "On" else "Set up", hint = "Answer and hang up from your Mac",
                    icon = R.drawable.ic_usb, isToDo = !phone.hasCallControl) { isExplaining = true }
            }
            Text(
                "You can change these at any time. Android asks you, or opens its own settings.",
                Modifier.padding(horizontal = 4.dp, vertical = 16.dp),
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
        Ask(
            "Call controls",
            if (phone.hasCallControl)
                "Your Mac turned this on over a USB cable. Android has no switch for it, so it stays on until you remove Relay."
            else "Android has no switch for this. Plug this phone into your Mac once with a USB cable, " +
                "with USB debugging on. Your Mac does the rest.",
            "OK", dismiss = null, close = { isExplaining = false }) { isExplaining = false }
    }
}

@Composable
private fun TurnOff(name: String, without: String, close: () -> Unit, openSettings: () -> Unit) {
    // Do Not Disturb keeps its capitals.
    val shown = if (name.startsWith("Do Not")) name else name.replaceFirstChar { it.lowercase() }
    Ask("Turn off $shown?", without, "Open settings", "Keep it on", close) { close(); openSettings() }
}
