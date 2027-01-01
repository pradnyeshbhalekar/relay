package local.relay.companion

import android.content.ClipboardManager
import android.content.Context
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlin.concurrent.thread

sealed interface Sending {
    data object Nothing : Sending
    data class Busy(val message: String) : Sending
    data class Finished(val isDone: Boolean, val message: String) : Sending
}

/** What the home screen is sending. Kept outside the screen, which can close before the Mac answers. */
object Outbox {
    const val HOME_ONLY = "To send files, be on the same Wi-Fi as your Mac"

    var state by mutableStateOf<Sending>(Sending.Nothing)
        private set

    fun sendFiles(context: Context, files: List<Uri>) {
        if (files.isEmpty() || state is Sending.Busy) return
        val relay = connected() ?: return
        if (relay.isMacAway) {
            state = Sending.Finished(false, HOME_ONLY)
            return
        }
        state = Sending.Busy(if (files.size == 1) "Sending the file…" else "Sending ${files.size} files…")
        // Cloud apps may download a file before it opens.
        thread(name = "relay-open") {
            val opened = files.mapNotNull { OutgoingFile.open(context, it) }
            relay.sendFiles(opened) { sent -> finish(sent == files.size, filesResult(sent, files.size)) }
        }
    }

    /** Reads the clipboard, so this may only run when someone taps the button for it. */
    fun sendClipboard(context: Context) {
        if (state is Sending.Busy) return
        val relay = connected() ?: return
        val clip = context.getSystemService(ClipboardManager::class.java).primaryClip
        val text = clip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.text?.toString().orEmpty()
        if (text.isEmpty()) {
            state = Sending.Finished(false, "There's no text on the clipboard")
            return
        }
        state = Sending.Busy("Sending the text…")
        relay.copyOnMac(text) { isDone -> finish(isDone, textResult(isDone)) }
    }

    /** Removes an old result. Anything still being sent carries on. */
    fun clearResult() {
        if (state is Sending.Finished) state = Sending.Nothing
    }

    fun filesResult(sent: Int, total: Int) = when {
        sent == total -> if (total == 1) "Saved in Downloads on your Mac" else "$total files saved on your Mac"
        sent == 0 -> if (total == 1) "The file wasn't sent" else "The files weren't sent"
        else -> "Only $sent of $total files were sent"
    }

    fun textResult(isDone: Boolean) = if (isDone) "Copied on your Mac" else "Your Mac didn't confirm it"

    private fun connected(): RelayListener? {
        val relay = RelayListener.current?.takeIf { it.isMacConnected }
        if (relay == null) state = Sending.Finished(false, "Your Mac isn't connected")
        return relay
    }

    private fun finish(isDone: Boolean, message: String) {
        Handler(Looper.getMainLooper()).post { state = Sending.Finished(isDone, message) }
    }
}
