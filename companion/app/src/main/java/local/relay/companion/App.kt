package local.relay.companion

import androidx.activity.compose.BackHandler
import androidx.compose.animation.Crossfade
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable

/** The pages you can open. Setup shows up by itself while the phone isn't paired. */
enum class Place { HOME, CONTROLS, TOUCHPAD, SETTINGS, PERMISSIONS, PAIRING }

/** How pairing goes. */
sealed interface PairState {
    data object Ready : PairState
    /** The camera is open. */
    data object Scanning : PairState
    data object Working : PairState
    data object Done : PairState
    data class Failed(val problem: String) : PairState
}

/** What the screens can ask the activity to do. */
class Actions(
    val start: () -> Unit = {},
    val fix: (Step) -> Unit = {},
    /** Opens the page where Android lets you turn it off. */
    val change: (Step) -> Unit = {},
    val skip: (Step) -> Unit = {},
    /** Opens the page where Android lets you turn phone files on or off. */
    val changeFiles: () -> Unit = {},
    /** Asks for the list of calls, or opens the page where Android lets you turn it off. */
    val changeCallLog: () -> Unit = {},
    /** Opens the page where Android lets you allow Do Not Disturb. */
    val changeQuiet: () -> Unit = {},
    val sendPhotos: () -> Unit = {},
    val sendFiles: () -> Unit = {},
    val scanDocument: () -> Unit = {},
    val scanCode: () -> Unit = {},
    val closeCode: () -> Unit = {},
    val openOnMac: (String) -> Unit = {},
    val copyToMac: (String) -> Unit = {},
    val pairWith: (String) -> Unit = {},
    val finishPairing: () -> Unit = {},
    val sendClipboard: () -> Unit = {},
    val cancelFiles: () -> Unit = {},
    val retryFiles: () -> Unit = {},
    val ringMac: (Boolean) -> Unit = {},
    val openRecent: (Recent.Item) -> Unit = {},
    val clearRecent: () -> Unit = {},
    val addTile: () -> Unit = {},
    val unpair: () -> Unit = {},
    val show: (Place) -> Unit = {},
    val closeMessage: () -> Unit = {},
)

private enum class Screen { WELCOME, SETUP, PAIRING, HOME, CONTROLS, TOUCHPAD, SETTINGS, PERMISSIONS }

@Composable
fun App(
    phone: PhoneState,
    /** False until you've been past the first page of the setup. */
    hasStarted: Boolean,
    place: Place,
    pairing: PairState,
    /** What a scanned code says, until you've decided what to do with it. */
    code: String?,
    message: String?,
    sending: Sending,
    transfer: Transfer?,
    actions: Actions,
) {
    val screen = when {
        // Stays for a moment after it worked.
        pairing == PairState.Done -> Screen.PAIRING
        !phone.isPaired -> when {
            !hasStarted && !phone.hasAccess -> Screen.WELCOME
            phone.step == Step.SCAN -> Screen.PAIRING
            else -> Screen.SETUP
        }
        else -> when (place) {
            Place.HOME -> Screen.HOME
            // Stays open while the Mac reconnects, but not for one that can't do this.
            Place.CONTROLS -> if (phone.mac?.hasControls == false) Screen.HOME else Screen.CONTROLS
            Place.TOUCHPAD -> when {
                phone.mac == null || phone.mac.touchpad != null -> Screen.TOUCHPAD
                phone.mac.hasControls -> Screen.CONTROLS
                else -> Screen.HOME
            }
            Place.SETTINGS -> Screen.SETTINGS
            Place.PERMISSIONS -> Screen.PERMISSIONS
            Place.PAIRING -> Screen.PAIRING
        }
    }
    val back = when {
        !phone.isPaired || screen == Screen.HOME || pairing == PairState.Done -> null
        screen == Screen.TOUCHPAD -> Place.CONTROLS
        screen == Screen.SETTINGS || screen == Screen.CONTROLS -> Place.HOME
        else -> Place.SETTINGS
    }
    BackHandler(enabled = back != null) { back?.let(actions.show) }

    // Compose makes this instant when animations are turned off in the phone's settings.
    Crossfade(screen) { shown ->
        when (shown) {
            Screen.WELCOME -> WelcomeScreen(actions.start)
            Screen.SETUP -> SetupScreen(phone, actions)
            Screen.PAIRING -> PairScreen(phone, pairing, actions)
            Screen.HOME -> HomeScreen(phone, sending, transfer, actions)
            Screen.CONTROLS -> ControlsScreen(phone, MacControls.media, MacControls.problem, actions)
            Screen.TOUCHPAD -> TouchpadScreen(phone, actions)
            Screen.SETTINGS -> SettingsScreen(phone, actions)
            Screen.PERMISSIONS -> PermissionsScreen(phone, actions)
        }
    }

    if (code != null) CodeSheet(code, phone.isConnected, actions)
    if (message != null) {
        AlertDialog(
            onDismissRequest = actions.closeMessage,
            confirmButton = { TextButton(onClick = actions.closeMessage) { Text("OK") } },
            text = { Text(message) },
        )
    }
}
