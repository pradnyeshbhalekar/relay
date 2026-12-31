package local.relay.companion

import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.OpenMultipleDocuments
import androidx.activity.result.contract.ActivityResultContracts.PickMultipleVisualMedia
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.activity.result.contract.ActivityResultContracts.RequestMultiplePermissions
import androidx.activity.viewModels
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.ViewModel
import androidx.lifecycle.lifecycleScope
import androidx.lifecycle.repeatOnLifecycle
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import kotlin.concurrent.thread
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** What the screens show. Android recreates the activity when the phone is turned, but keeps this. */
class MainModel : ViewModel() {
    var phone by mutableStateOf(PhoneState())
    var isPairing by mutableStateOf(false)
    var isInSettings by mutableStateOf(false)
    /** Shown in a dialog until it's closed. */
    var message by mutableStateOf<String?>(null)
}

/** Setup, status and sending. Relay does its work in RelayListener, so this can stay closed. */
class MainActivity : ComponentActivity() {
    private val model: MainModel by viewModels()

    private val permissions = registerForActivityResult(RequestMultiplePermissions()) { results ->
        RelayListener.current?.permissionsChanged()
        refresh()
        // After two refusals Android stops asking, so go to the app's settings instead.
        if (results.any { (permission, isAllowed) -> !isAllowed && !shouldShowRequestPermissionRationale(permission) }) {
            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
        }
    }

    private val filePicker = registerForActivityResult(PickFiles()) { Outbox.sendFiles(applicationContext, it) }

    /** Android's own picker. Relay only gets to see what you choose in it. */
    private val photoPicker =
        registerForActivityResult(PickMultipleVisualMedia()) { Outbox.sendFiles(applicationContext, it) }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()
        refresh()
        setContent {
            Look {
                App(
                    phone = model.phone,
                    isPairing = model.isPairing,
                    isInSettings = model.isInSettings,
                    message = model.message,
                    sending = Outbox.state,
                    actions = Actions(
                        fix = ::fix,
                        skip = { PhoneState.skip(this, it); refresh() },
                        sendPhotos = {
                            pick { photoPicker.launch(PickVisualMediaRequest(PickVisualMedia.ImageAndVideo)) }
                        },
                        sendFiles = { pick { filePicker.launch(arrayOf("*/*")) } },
                        sendClipboard = { Outbox.sendClipboard(applicationContext) },
                        ringMac = ::ringMac,
                        clearRecent = { Recent.clear(this); refresh() },
                        unpair = ::unpair,
                        showSettings = { model.isInSettings = it },
                        closeMessage = { model.message = null },
                    ),
                )
            }
        }
        lifecycleScope.launch {
            repeatOnLifecycle(Lifecycle.State.RESUMED) {
                while (true) {
                    refresh()
                    delay(1000)
                }
            }
        }
    }

    override fun onResume() {
        super.onResume()
        // It may not have been allowed to start in the background.
        if (RelayListener.current != null && Pairing.isPaired(this)) StayAwake.start(this)
    }

    override fun onStop() {
        super.onStop()
        // An old result would be confusing the next time Relay is opened.
        if (!isChangingConfigurations) Outbox.clearResult()
    }

    private fun refresh() { model.phone = PhoneState.read(this) }

    private fun fix(step: Step) = when (step) {
        Step.ACCESS -> startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS).putExtra(
            Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,
            ComponentName(this, RelayListener::class.java).flattenToString()))
        Step.BACKGROUND ->
            startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName")))
        Step.CALLS -> permissions.launch(CALL_PERMISSIONS)
        Step.TEXTS -> permissions.launch(TEXT_PERMISSIONS)
        Step.ALERTS -> permissions.launch(ALERT_PERMISSIONS)
        Step.SCAN -> scan()
    }

    private fun scan() {
        val options = GmsBarcodeScannerOptions.Builder().setBarcodeFormats(Barcode.FORMAT_QR_CODE).build()
        GmsBarcodeScanning.getClient(this, options).startScan()
            .addOnSuccessListener { pair(it.rawValue.orEmpty()) }
            .addOnFailureListener {
                model.message =
                    "The scanner isn't ready yet. Android may still be downloading it, so try again in a minute."
            }
    }

    private fun pair(code: String) {
        if (model.isPairing) return
        model.isPairing = true
        val app = applicationContext
        thread(name = "relay-pair") {
            val problem = CodePairing.pair(app, code)
            runOnUiThread {
                model.isPairing = false
                model.message = problem
                // The home screen shows whether the Mac has connected.
                if (problem == null) model.isInSettings = false
                model.phone = PhoneState.read(app)
            }
        }
    }

    private fun unpair() {
        Pairing.unpair(this)
        RelayListener.current?.restartServer()
        model.isInSettings = false
        refresh()
    }

    private fun pick(open: () -> Unit) {
        Outbox.clearResult()
        try {
            open()
        } catch (_: ActivityNotFoundException) {
            model.message = "This phone has no app for choosing files."
        }
    }

    private fun ringMac(isOn: Boolean) {
        if (isOn && CallService.list().length() > 0) {
            model.message = "Your Mac can't ring during a call."
            return
        }
        val answered = { isDone: Boolean ->
            runOnUiThread {
                if (!isDone) model.message =
                    if (isOn) "Your Mac didn't confirm that it's ringing." else "Your Mac didn't confirm it. Click Stop there."
                refresh()
            }
        }
        val relay = RelayListener.current
        if (relay == null) answered(false) else relay.ringMac(isOn, answered)
    }
}

/** Leaves out things like online documents, which can't be sent as a file. */
private class PickFiles : OpenMultipleDocuments() {
    override fun createIntent(context: Context, input: Array<String>) =
        super.createIntent(context, input).addCategory(Intent.CATEGORY_OPENABLE)
}
