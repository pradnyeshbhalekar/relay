package local.relay.companion

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.widget.Toast
import kotlin.concurrent.thread

/** "Send to Mac" in the Share menu, and "Copy to Mac" in the menu for selected text. */
class SendActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        // Android can recreate this screen, which mustn't send everything twice.
        if (state != null) return finish()
        val app = applicationContext
        val relay = RelayListener.current?.takeIf { it.isMacConnected }
        val files = sharedFiles()
        val text = (intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)
            ?: intent.getCharSequenceExtra(Intent.EXTRA_TEXT))?.toString().orEmpty()
        when {
            relay == null -> tell(app, "Your Mac isn't connected")
            files.isNotEmpty() -> {
                tell(app, "Sending to your Mac…")
                // Cloud apps may download a file before it opens, so this screen waits for that.
                thread(name = "relay-open") {
                    val opened = files.mapNotNull { OutgoingFile.open(app, it) }
                    runOnUiThread { finish() }
                    relay.sendFiles(opened) { sent -> tell(app, result(sent, files.size)) }
                }
                return
            }
            text.isEmpty() -> tell(app, "There's nothing to send")
            else -> relay.copyOnMac(text) { isDone ->
                tell(app, if (isDone) "Copied on your Mac" else "Your Mac didn't confirm it")
            }
        }
        finish()
    }

    private fun sharedFiles(): List<Uri> = when (intent.action) {
        Intent.ACTION_SEND -> listOfNotNull(intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java))
        Intent.ACTION_SEND_MULTIPLE ->
            intent.getParcelableArrayListExtra(Intent.EXTRA_STREAM, Uri::class.java).orEmpty().filterNotNull()
        else -> emptyList()
    }

    private fun result(sent: Int, total: Int) = when {
        sent == total -> if (total == 1) "Saved in Downloads on your Mac" else "$total files saved on your Mac"
        sent == 0 -> if (total == 1) "The file wasn't sent" else "The files weren't sent"
        else -> "Only $sent of $total files were sent"
    }

    private fun tell(app: Context, message: String) {
        Handler(Looper.getMainLooper()).post { Toast.makeText(app, message, Toast.LENGTH_SHORT).show() }
    }
}
