package local.relay.companion

import androidx.activity.compose.BackHandler
import androidx.compose.animation.Crossfade
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable

/** What the screens can ask the activity to do. */
class Actions(
    val fix: (Step) -> Unit = {},
    val skip: (Step) -> Unit = {},
    val sendPhotos: () -> Unit = {},
    val sendFiles: () -> Unit = {},
    val sendClipboard: () -> Unit = {},
    val ringMac: (Boolean) -> Unit = {},
    val clearRecent: () -> Unit = {},
    val unpair: () -> Unit = {},
    val showSettings: (Boolean) -> Unit = {},
    val closeMessage: () -> Unit = {},
)

private enum class Screen { SETUP, HOME, SETTINGS }

@Composable
fun App(
    phone: PhoneState,
    isPairing: Boolean,
    isInSettings: Boolean,
    message: String?,
    sending: Sending,
    actions: Actions,
) {
    val screen = when {
        !phone.isPaired -> Screen.SETUP
        isInSettings -> Screen.SETTINGS
        else -> Screen.HOME
    }
    BackHandler(enabled = screen == Screen.SETTINGS) { actions.showSettings(false) }

    // Compose makes this instant when animations are turned off in the phone's settings.
    Crossfade(screen) { shown ->
        when (shown) {
            Screen.SETUP -> SetupScreen(phone, isPairing, actions)
            Screen.HOME -> HomeScreen(phone, sending, actions)
            Screen.SETTINGS -> SettingsScreen(phone, isPairing, actions)
        }
    }

    if (message != null) {
        AlertDialog(
            onDismissRequest = actions.closeMessage,
            confirmButton = { TextButton(onClick = actions.closeMessage) { Text("OK") } },
            text = { Text(message) },
        )
    }
}
