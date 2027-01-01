package local.relay.companion

import android.content.ClipDescription
import android.content.ClipboardManager
import android.content.Context
import android.os.Handler
import android.os.Looper
import java.io.DataInputStream
import java.io.DataOutputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.Executors
import kotlin.concurrent.thread
import kotlin.system.exitProcess

/** What [CopyHelper] and [CopyWatch] agree on. Each text is its length in bytes, and then the text. */
object CopyLink {
    const val PORT = 47112
    const val READY = 1
    /** In bytes. The same as for copying by hand. */
    const val LONGEST = 100_000
    /** Raise this when CopyHelper changes, so that one still running from an older version is replaced. */
    const val APP = "copy1"
    /** Set on what Relay puts on the clipboard for the Mac, which mustn't go back. */
    const val FROM_MAC = "local.relay.companion.FROM_MAC"
}

/**
 * Tells Relay about text you copy on this phone. Apps can't see the clipboard in the background, but adb's own account
 * can, so Relay on the Mac starts this through adb, like [AudioHelper]. It only looks at the clipboard while Relay is
 * connected to it, and waits without using power the rest of the time. Nothing is saved or printed.
 */
object CopyHelper {
    @JvmStatic
    fun main(arguments: Array<String>) {
        try {
            val secret = System.getenv("RELAY_SECRET").orEmpty()
            require(HelperLink.isSecret(secret)) { "No secret" }
            val clipboard = ClipboardManager::class.java.getDeclaredConstructor(Context::class.java, Handler::class.java)
                .apply { isAccessible = true }.newInstance(AdbAccount.context(), Handler(Looper.getMainLooper()))
            val copies = CopyServer(ServerSocket(CopyLink.PORT, 4, InetAddress.getByName("127.0.0.1")), secret, clipboard)
            thread {
                runCatching { copies.run() }.onFailure { println("Failed: ${it.javaClass.name}") }
                exitProcess(1)
            }
            println("Ready")
            // Android says here when something is copied.
            Looper.loop()
        } catch (error: Throwable) {
            println("Failed: $error")
            exitProcess(1)
        }
    }
}

/** The part of [CopyHelper] that Relay connects to. */
class CopyServer(private val server: ServerSocket, private val secret: String, private val clipboard: ClipboardManager) {
    /** Only the latest one is served, because an older one is from before Relay restarted. */
    private var client: Socket? = null

    fun run() {
        while (true) {
            val socket = server.accept()
            thread { runCatching { socket.use(::serve) } }
        }
    }

    private fun serve(socket: Socket) {
        socket.tcpNoDelay = true
        socket.soTimeout = 2_000
        val input = DataInputStream(socket.getInputStream())
        val output = DataOutputStream(socket.getOutputStream())
        if (!HelperLink.isRelay(input, output, CopyLink.APP, secret)) return
        synchronized(this) { client.also { client = socket } }?.let { runCatching { it.close() } }
        val sender = Executors.newSingleThreadExecutor()
        var last = 0L
        val listener = ClipboardManager.OnPrimaryClipChangedListener {
            runCatching {
                // Android can say the same thing twice.
                val time = clipboard.primaryClipDescription?.timestamp ?: 0
                if (time != 0L && time == last) return@runCatching
                last = time
                val text = newText() ?: return@runCatching
                sender.execute {
                    runCatching { output.writeInt(text.size); output.write(text); output.flush() }
                        .onFailure { runCatching { socket.close() } }
                }
            }
        }
        clipboard.addPrimaryClipChangedListener(listener)
        try {
            output.write(CopyLink.READY)
            socket.soTimeout = 0
            // Relay says nothing more, so this waits until it's gone.
            while (input.read() != -1) Unit
        } finally {
            clipboard.removePrimaryClipChangedListener(listener)
            sender.shutdownNow()
            synchronized(this) { if (client === socket) client = null }
        }
    }

    /** What was just copied, or null if it isn't for the Mac. Passwords are left out before they're read. */
    private fun newText(): ByteArray? {
        if (!isWanted(clipboard.primaryClipDescription)) return null
        val clip = clipboard.primaryClip ?: return null
        // Something else may have been copied in between.
        if (!isWanted(clip.description) || clip.itemCount == 0) return null
        val text = clip.getItemAt(0).text?.toString() ?: return null
        if (text.length > CopyLink.LONGEST) return null
        return text.toByteArray().takeIf { it.size in 1..CopyLink.LONGEST }
    }

    private fun isWanted(about: ClipDescription?): Boolean {
        if (about == null) return false
        val extras = about.extras
        if (extras?.getBoolean(ClipDescription.EXTRA_IS_SENSITIVE) == true) return false
        if (extras?.getBoolean(CopyLink.FROM_MAC) == true) return false
        return about.hasMimeType(ClipDescription.MIMETYPE_TEXT_PLAIN) || about.hasMimeType(ClipDescription.MIMETYPE_TEXT_HTML)
    }
}
