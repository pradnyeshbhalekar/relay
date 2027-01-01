package local.relay.companion

import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.provider.Settings
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.PickVisualMediaRequest
import androidx.activity.result.contract.ActivityResultContracts.OpenMultipleDocuments
import androidx.activity.result.contract.ActivityResultContracts.PickMultipleVisualMedia
import androidx.activity.result.contract.ActivityResultContracts.PickVisualMedia
import androidx.activity.result.contract.ActivityResultContracts.RequestMultiplePermissions
import androidx.activity.result.contract.ActivityResultContracts.StartIntentSenderForResult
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
import com.google.mlkit.vision.documentscanner.GmsDocumentScannerOptions
import com.google.mlkit.vision.documentscanner.GmsDocumentScanning
import com.google.mlkit.vision.documentscanner.GmsDocumentScanningResult
import java.io.File
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.concurrent.thread
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

/** What the screens show. Android recreates the activity when the phone is turned, but keeps this. */
class MainModel : ViewModel() {
    var phone by mutableStateOf(PhoneState())
    var hasStarted by mutableStateOf(false)
    var place by mutableStateOf(Place.HOME)
    var pairing by mutableStateOf<PairState>(PairState.Ready)
    /** What a scanned code says. Only kept until you close it. */
    var code by mutableStateOf<String?>(null)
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
                    hasStarted = model.hasStarted,
                    place = model.place,
                    pairing = model.pairing,
                    code = model.code,
                    message = model.message,
                    sending = Outbox.text,
                    transfer = Outbox.transfer,
                    actions = Actions(
                        start = { model.hasStarted = true },
                        fix = ::fix,
                        change = ::change,
                        changeFiles = ::changeFiles,
                        changeQuiet = { startActivity(Intent(Settings.ACTION_NOTIFICATION_POLICY_ACCESS_SETTINGS)) },
                        changeCallLog = {
                            if (model.phone.hasCallLog) open(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
                            else permissions.launch(arrayOf(CallHistory.PERMISSION))
                        },
                        skip = { PhoneState.skip(this, it); refresh() },
                        sendPhotos = {
                            pick { photoPicker.launch(PickVisualMediaRequest(PickVisualMedia.ImageAndVideo)) }
                        },
                        sendFiles = { pick { filePicker.launch(arrayOf("*/*")) } },
                        scanDocument = ::scanDocument,
                        scanCode = ::scanCode,
                        closeCode = { model.code = null },
                        openOnMac = { model.code = null; Outbox.openLink(it) },
                        copyToMac = { model.code = null; Outbox.sendCode(it) },
                        pairWith = { model.code = null; model.place = Place.PAIRING; pair(it) },
                        finishPairing = { model.place = Place.HOME; model.pairing = PairState.Ready },
                        sendClipboard = { Outbox.sendClipboard(applicationContext) },
                        cancelFiles = Outbox::cancelFiles,
                        retryFiles = { Outbox.retryFiles(applicationContext) },
                        addTile = ::addTile,
                        ringMac = ::ringMac,
                        openRecent = { model.message = Recent.open(this, it) },
                        clearRecent = { Recent.clear(this); refresh() },
                        unpair = ::unpair,
                        show = { model.place = it; if (model.pairing is PairState.Failed) model.pairing = PairState.Ready },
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
        // You may be coming back from Android's settings.
        RelayListener.current?.accessChanged()
    }

    override fun onStart() {
        super.onStart()
        Outbox.screenOpened(this)
    }

    override fun onStop() {
        super.onStop()
        Outbox.screenClosed(this)
        // An old result would be confusing the next time Relay is opened.
        if (!isChangingConfigurations) Outbox.clearResult(keepsFailed = true)
    }

    private fun refresh() { model.phone = PhoneState.read(this) }

    private fun fix(step: Step) = when (step) {
        Step.ACCESS -> change(step)
        Step.SCAN -> scanToPair()
        Step.BACKGROUND -> open(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS)
        Step.CALLS -> permissions.launch(CALL_PERMISSIONS)
        Step.TEXTS -> permissions.launch(TEXT_PERMISSIONS)
        // Notifications can also be off while the permission is there, and then Android doesn't ask.
        Step.ALERTS -> if (checkSelfPermission(ALERT_PERMISSIONS[0]) == PackageManager.PERMISSION_GRANTED) change(step)
            else permissions.launch(ALERT_PERMISSIONS)
    }

    /** Apps can't turn off their own permissions, so this opens the page for it. */
    private fun change(step: Step) = when (step) {
        Step.ACCESS -> startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS).putExtra(
            Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,
            ComponentName(this, RelayListener::class.java).flattenToString()))
        Step.ALERTS -> startActivity(Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
            .putExtra(Settings.EXTRA_APP_PACKAGE, packageName))
        else -> open(Settings.ACTION_APPLICATION_DETAILS_SETTINGS)
    }

    private fun changeFiles() = try {
        open(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION)
    } catch (_: ActivityNotFoundException) {
        startActivity(Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
    }

    private fun open(page: String) = startActivity(Intent(page, Uri.parse("package:$packageName")))

    // Scanning. Google's scanners bring their own camera screen, so Relay needs no camera permission.

    private fun scanToPair() {
        model.pairing = PairState.Scanning
        openScanner(
            Barcode.FORMAT_QR_CODE, onCode = ::pair, onClosed = { model.pairing = PairState.Ready },
            onProblem = { model.pairing = PairState.Failed(it) })
    }

    private fun scanCode() =
        openScanner(Barcode.FORMAT_ALL_FORMATS, onCode = ::codeScanned, onClosed = {}, onProblem = { model.message = it })

    private fun openScanner(format: Int, onCode: (String) -> Unit, onClosed: () -> Unit, onProblem: (String) -> Unit) {
        val options = GmsBarcodeScannerOptions.Builder().setBarcodeFormats(format).enableAutoZoom().build()
        GmsBarcodeScanning.getClient(this, options).startScan()
            .addOnSuccessListener { onCode(it.rawValue.orEmpty()) }
            .addOnCanceledListener(onClosed)
            .addOnFailureListener { onProblem(SCANNER_NOT_READY) }
    }

    /** Only shows it. What happens next is up to you. */
    internal fun codeScanned(code: String) {
        if (code.isBlank()) model.message = "There's no text in that code." else model.code = code
    }

    private val documentScanner = registerForActivityResult(StartIntentSenderForResult()) { result ->
        if (result.resultCode == RESULT_OK) {
            GmsDocumentScanningResult.fromActivityResultIntent(result.data)?.pdf?.let { documentScanned(it.uri) }
        }
    }

    private fun scanDocument() {
        Outbox.clearResult()
        val options = GmsDocumentScannerOptions.Builder()
            .setScannerMode(GmsDocumentScannerOptions.SCANNER_MODE_FULL)
            .setGalleryImportAllowed(true)
            .setResultFormats(GmsDocumentScannerOptions.RESULT_FORMAT_PDF)
            .build()
        GmsDocumentScanning.getClient(options).getStartScanIntent(this)
            .addOnSuccessListener { documentScanner.launch(IntentSenderRequest.Builder(it).build()) }
            .addOnFailureListener { model.message = SCANNER_NOT_READY }
    }

    /** The scanner leaves the PDF in Relay's own cache. Nothing outside of that is sent. */
    internal fun documentScanned(pdf: Uri) {
        val file = pdf.path?.let(::File)?.canonicalFile
        if (pdf.scheme != "file" || file?.startsWith(cacheDir.canonicalFile) != true) {
            model.message = "The scan couldn't be read."
            return
        }
        val time = SimpleDateFormat("d MMM yyyy, HH.mm", Locale.getDefault()).format(Date())
        Outbox.sendScan(this, file, "Scan $time.pdf")
    }

    internal fun pair(code: String) {
        if (model.pairing == PairState.Working) return
        model.pairing = PairState.Working
        val app = applicationContext
        thread(name = "relay-pair") {
            val problem = CodePairing.pair(app, code)
            runOnUiThread {
                model.pairing = if (problem == null) PairState.Done else PairState.Failed(problem)
                model.phone = PhoneState.read(app)
            }
        }
    }

    private fun unpair() {
        Pairing.unpair(this)
        RelayListener.current?.restartServer()
        model.place = Place.HOME
        model.pairing = PairState.Ready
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

    private fun addTile() = SendTile.add(this) { isAdded ->
        // Android stops asking after a few refusals.
        if (!isAdded) model.message = "You can also add it yourself: swipe down twice and tap the pencil."
        refresh()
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

private const val SCANNER_NOT_READY =
    "The scanner isn't ready yet. Android may still be downloading it, so try again in a minute."

/** Leaves out things like online documents, which can't be sent as a file. */
private class PickFiles : OpenMultipleDocuments() {
    override fun createIntent(context: Context, input: Array<String>) =
        super.createIntent(context, input).addCategory(Intent.CATEGORY_OPENABLE)
}
