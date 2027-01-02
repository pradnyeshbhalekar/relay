package local.relay.companion

import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.view.WindowManager
import android.widget.Toast
import androidx.activity.ComponentActivity
import androidx.activity.compose.setContent
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay

/** "Send to Mac" in the Share menu, and "Copy to Mac" in the menu for selected text. */
class SendActivity : ComponentActivity() {
    private var isOpen by mutableStateOf(true)
    /** Android only lets Relay open the files while this screen is there. */
    private var isReading = false

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        // Android can recreate this screen, which mustn't send everything twice.
        if (state != null) return finish()
        val files = sharedFiles()
        if (files.isEmpty()) {
            sendText()
            return finish()
        }
        isReading = true
        Outbox.sendFiles(this, files) {
            isReading = false
            if (!isOpen) finish()
        }
        setContent {
            Look {
                val transfer = Outbox.transfer
                // It ended while another app was in front, and a toast said so.
                LaunchedEffect(transfer == null) { if (transfer == null) close() }
                if (isOpen && transfer != null) {
                    SendSheet(
                        RelayListener.current?.mac?.name, transfer, Outbox::cancelFiles,
                        retry = { Outbox.retryFiles(this) }, close = ::close)
                }
            }
        }
    }

    override fun onStart() {
        super.onStart()
        if (isOpen) Outbox.screenOpened(this)
    }

    override fun onStop() {
        super.onStop()
        Outbox.screenClosed(this)
    }

    /** Sending carries on without the sheet. */
    private fun close() {
        isOpen = false
        Outbox.screenClosed(this)
        Outbox.clearResult()
        // Until the files are open, the app below can already be used.
        if (isReading) window.addFlags(
            WindowManager.LayoutParams.FLAG_NOT_TOUCHABLE or WindowManager.LayoutParams.FLAG_NOT_FOCUSABLE)
        else finish()
    }

    private fun sendText() {
        val app = applicationContext
        val text = (intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)
            ?: intent.getCharSequenceExtra(Intent.EXTRA_TEXT))?.toString().orEmpty()
        if (text.isEmpty()) tell(app, "There's nothing to send") else Outbox.copy(text) { _, message -> tell(app, message) }
    }

    private fun sharedFiles(): List<Uri> = when (intent.action) {
        Intent.ACTION_SEND -> listOfNotNull(intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java))
        Intent.ACTION_SEND_MULTIPLE ->
            intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java).orEmpty().filterNotNull()
        else -> emptyList()
    }

    private fun tell(app: Context, message: String) = Toast.makeText(app, message, Toast.LENGTH_SHORT).show()
}

/** Over the app you share from. Closes by itself once everything has been sent. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SendSheet(macName: String?, transfer: Transfer, cancel: () -> Unit, retry: () -> Unit, close: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    val sheet = rememberModalBottomSheetState(skipPartiallyExpanded = true)
    val isDone = transfer.end?.let { it.problem == null } == true
    LaunchedEffect(isDone) {
        if (!isDone) return@LaunchedEffect
        delay(1_600)
        sheet.hide()
        close()
    }
    ModalBottomSheet(onDismissRequest = close, sheetState = sheet, containerColor = colors.surfaceContainerHigh) {
        Column(
            Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).padding(start = 24.dp, end = 24.dp, bottom = 12.dp),
        ) {
            Text(
                "Send to ${macName ?: "your Mac"}", Modifier.semantics { heading() },
                color = colors.onSurface, style = MaterialTheme.typography.headlineSmall)
            transferNames(transfer)?.let {
                Text(
                    it, Modifier.padding(top = 4.dp), color = colors.onSurfaceVariant, maxLines = 2,
                    overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodyMedium)
            }
            TransferStatus(transfer, cancel, retry, Modifier.padding(top = 20.dp))
        }
    }
}
