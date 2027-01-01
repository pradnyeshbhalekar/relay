package local.relay.companion

import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.widget.Toast
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import java.io.File
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.thread
import kotlin.concurrent.withLock

/** How copying text to the Mac goes. Files have their own [Transfer]. */
sealed interface Sending {
    data object Nothing : Sending
    data class Busy(val message: String) : Sending
    data class Finished(val isDone: Boolean, val message: String) : Sending
}

/** What the screens show about the files on their way to the Mac. */
data class Transfer(
    val total: Int,
    /** The file being sent, counted from 0. */
    val current: Int = 0,
    /** Null while the phone is still getting the file ready. */
    val name: String? = null,
    /** All of them, as far as they're known. */
    val names: List<String> = emptyList(),
    /** How much of everything the Mac has confirmed, from 0 to 1. Null if the size of a file is unknown. */
    val progress: Float? = null,
    val isCancelling: Boolean = false,
    /** Null while it's being sent. */
    val end: End? = null,
) {
    data class End(
        val sent: Int,
        val isCancelled: Boolean = false,
        /** Why it went wrong, or null if it didn't. */
        val problem: String? = null,
        val canRetry: Boolean = false,
    )
}

/** What this phone is sending. Kept outside the screens, which can close before the Mac answers. */
object Outbox {
    const val HOME_ONLY = "To send files, be on the same Wi-Fi as your Mac"
    private const val NOT_CONNECTED = "Your Mac isn't connected"
    /** In bytes. The same as for copying the other way. */
    private const val LONGEST_TEXT = 100_000
    /** Often enough to look smooth, without drawing for every piece of a file. */
    private const val PROGRESS_EVERY = 200L

    private val main = Handler(Looper.getMainLooper())

    var text by mutableStateOf<Sending>(Sending.Nothing)
        private set
    /** Null when there's nothing to show. */
    var transfer by mutableStateOf<Transfer?>(null)
        private set

    /** A file to send. [scan] is set for a document scanned in Relay, which is removed afterwards. */
    private class Source(val uri: Uri, val scan: File? = null, val name: String = "") {
        fun open(context: Context) = if (scan == null) OutgoingFile.open(context, uri) else OutgoingFile.open(scan, name)

        /** Permission for a shared file ends with the screen it was shared to. */
        fun canRead(context: Context) = scan?.canRead()
            ?: (context.checkUriPermission(
                uri, Process.myPid(), Process.myUid(), Intent.FLAG_GRANT_READ_URI_PERMISSION) ==
                PackageManager.PERMISSION_GRANTED)
    }

    private class Item(val source: Source) {
        /** Set once the phone has tried to open it. */
        var isReady = false
        /** Null if it couldn't be opened. */
        var file: OutgoingFile? = null
        var isSent = false
    }

    /** Files that are sent one after the other. More can join while it's busy. Everything in it is guarded by [lock]. */
    private class Job {
        val items = mutableListOf<Item>()
        var current = 0
        var confirmed = 0L
        var isCancelled = false
        var isOver = false
    }

    private val lock = ReentrantLock()
    private val changed = lock.newCondition()
    private var job: Job? = null
    private var unsent = emptyList<Source>()
    private val screens = mutableSetOf<Any>()

    // Files

    /**
     * Joins the files that are already being sent, if there are any. [opened] runs on the main thread once the phone
     * no longer needs the permission that came with them.
     */
    fun sendFiles(context: Context, files: List<Uri>, opened: () -> Unit = {}) =
        send(context, files.map { Source(it) }, opened)

    fun sendScan(context: Context, scan: File, name: String) =
        send(context, listOf(Source(Uri.fromFile(scan), scan, name)))

    private fun send(context: Context, files: List<Source>, opened: () -> Unit = {}) {
        val app = context.applicationContext
        if (files.isEmpty()) return opened()
        val new = files.map(::Item)
        var isNew = false
        val joined = lock.withLock {
            val running = job?.takeIf { !it.isOver && !it.isCancelled }
            isNew = running == null
            // One that's being cancelled is left to end by itself.
            (running ?: Job().also { job = it }).also { it.items += new }
        }
        if (isNew) {
            val problem = filesProblem()
            if (problem != null) {
                lock.withLock { joined.isOver = true; job = null }
                unsent = files
                transfer = Transfer(files.size, end = Transfer.End(0, problem = problem, canRetry = files.all { it.canRead(app) }))
                return opened()
            }
        }
        show(joined)
        // Cloud apps may download a file before it opens.
        thread(name = "relay-open") {
            for (item in new) {
                val isWanted = lock.withLock { !joined.isOver && !joined.isCancelled }
                val file = if (isWanted) item.source.open(app) else null
                lock.withLock {
                    if (joined.isOver) file?.close() else item.file = file
                    item.isReady = true
                    changed.signalAll()
                }
            }
            main.post(opened)
        }
        if (isNew) thread(name = "relay-files") { run(app, joined) }
    }

    private fun run(app: Context, job: Job) {
        var problem: String? = null
        while (true) {
            val item = lock.withLock {
                while (!job.isCancelled && job.items.getOrNull(job.current)?.isReady == false) changed.await()
                job.items.getOrNull(job.current)?.takeIf { !job.isCancelled }.also { if (it == null) job.isOver = true }
            } ?: break
            publish(job)
            val file = item.file
            var shown = 0L
            val result = if (file == null) OutgoingFile.Result.UNREADABLE else {
                val relay = RelayListener.current
                relay?.sendFile(file) { confirmed ->
                    lock.withLock { job.confirmed = confirmed }
                    val now = System.nanoTime() / 1_000_000
                    if (now - shown >= PROGRESS_EVERY || confirmed == file.size) { shown = now; publish(job) }
                } ?: OutgoingFile.Result.REFUSED
            }
            file?.close()
            when (result) {
                OutgoingFile.Result.SENT -> Recent.add(app, file!!.name, isFromMac = false)
                OutgoingFile.Result.UNREADABLE -> problem = "Your phone couldn't read the file"
                OutgoingFile.Result.REFUSED -> problem = filesProblem() ?: "Your Mac didn't save it"
            }
            lock.withLock {
                item.isSent = result == OutgoingFile.Result.SENT
                job.current++
                job.confirmed = 0
            }
        }
        val items = lock.withLock {
            job.items.forEach { it.file?.close() }
            job.items.toList()
        }
        val left = items.filter { !it.isSent }.map { it.source }
        val isCancelled = job.isCancelled && left.isNotEmpty()
        val end = Transfer.End(
            sent = items.size - left.size, isCancelled = isCancelled,
            problem = problem.takeIf { left.isNotEmpty() && !isCancelled },
            canRetry = left.isNotEmpty() && !isCancelled && left.all { it.canRead(app) })
        items.filter { it.isSent || isCancelled }.forEach { it.source.scan?.delete() }
        main.post {
            // Newer files may have been chosen in the meantime.
            if (this.job !== job) return@post
            lock.withLock { this.job = null }
            unsent = left
            transfer = Transfer(items.size, names = items.mapNotNull { it.file?.name }, end = end)
            // Without a screen to show it on.
            if (screens.isEmpty()) {
                Toast.makeText(app, transferTitle(transfer!!), Toast.LENGTH_SHORT).show()
                if (end.problem == null) transfer = null
            }
        }
    }

    /** Stops after what the Mac already has. Files it has saved stay there. */
    fun cancelFiles() {
        val job = job ?: return
        val file = lock.withLock {
            job.isCancelled = true
            changed.signalAll()
            job.items.getOrNull(job.current)?.file
        }
        file?.cancel()
        show(job)
    }

    fun retryFiles(context: Context) = send(context, unsent)

    private fun publish(job: Job) { main.post { if (this.job === job) show(job) } }

    private fun show(job: Job) {
        transfer = lock.withLock {
            val sizes = job.items.map { it.file?.size ?: if (it.isReady && it.file == null) 0L else null }
            val now = sizes.getOrNull(job.current)
            val all = if (sizes.any { it == null }) null else sizes.sumOf { it!! }
            Transfer(
                total = job.items.size,
                current = job.current.coerceAtMost(job.items.size - 1),
                name = job.items.getOrNull(job.current)?.file?.name,
                names = job.items.mapNotNull { it.file?.name },
                // A file can turn out larger than its app said.
                progress = if (all == null || all == 0L || job.confirmed > (now ?: 0)) null
                    else ((sizes.take(job.current).sumOf { it!! } + job.confirmed).toFloat() / all).coerceIn(0f, 1f),
                isCancelling = job.isCancelled)
        }
    }

    private fun filesProblem(): String? {
        val relay = RelayListener.current
        return when {
            relay?.isMacConnected != true -> NOT_CONNECTED
            relay.isMacAway -> HOME_ONLY
            else -> null
        }
    }

    /** While none of Relay's screens are open, a toast says how it went. */
    fun screenOpened(screen: Any) { screens += screen }
    fun screenClosed(screen: Any) { screens -= screen }

    // Text

    /** Reads the clipboard, so this may only run when someone taps the button for it. */
    fun sendClipboard(context: Context) {
        if (text is Sending.Busy) return
        text = Sending.Busy("Copying to your Mac…")
        copyClipboard(context) { isDone, message -> text = Sending.Finished(isDone, message) }
    }

    /** What a scanned code says. Shown on the home screen like the clipboard. */
    fun sendCode(code: String) {
        if (text is Sending.Busy) return
        text = Sending.Busy("Copying to your Mac…")
        copy(code) { isDone, message -> text = Sending.Finished(isDone, message) }
    }

    fun openLink(link: String) {
        val isSent = RelayListener.current?.openOnMac(link) == true
        text = Sending.Finished(isSent, if (isSent) "Sent to your Mac" else NOT_CONNECTED)
    }

    /** The screen that calls this has to have the focus, or Android says the clipboard is empty. */
    fun copyClipboard(context: Context, done: (isDone: Boolean, message: String) -> Unit) {
        // Android shows a notice when an app reads it, so not without a reason.
        if (RelayListener.current?.isMacConnected != true) return done(false, NOT_CONNECTED)
        val clip = context.getSystemService(ClipboardManager::class.java).primaryClip
        val copied = clip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.text?.toString().orEmpty()
        if (copied.isEmpty()) done(false, "There's no text on the clipboard") else copy(copied, done)
    }

    /** [done] runs on the main thread. */
    fun copy(text: String, done: (isDone: Boolean, message: String) -> Unit) {
        val relay = RelayListener.current?.takeIf { it.isMacConnected } ?: return done(false, NOT_CONNECTED)
        if (text.toByteArray().size > LONGEST_TEXT) return done(false, "That text is too long to copy")
        relay.copyOnMac(text) { isDone ->
            main.post { done(isDone, if (isDone) "Copied on your Mac" else "Your Mac didn't confirm it") }
        }
    }

    /** Removes old results, except what can be tried again if [keepsFailed]. Anything still being sent carries on. */
    fun clearResult(keepsFailed: Boolean = false) {
        if (text is Sending.Finished) text = Sending.Nothing
        val end = transfer?.end ?: return
        if (!keepsFailed || !end.canRetry) {
            transfer = null
            // Nothing can send them again from here.
            unsent.forEach { it.scan?.delete() }
            unsent = emptyList()
        }
    }
}
