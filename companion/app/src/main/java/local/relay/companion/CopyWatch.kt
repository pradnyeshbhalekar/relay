package local.relay.companion

import android.content.Context
import java.io.DataInputStream
import java.net.Socket
import kotlin.concurrent.thread

/** Hears from [CopyHelper] what's copied on this phone, until it's stopped. */
class CopyWatch private constructor(private val socket: Socket) {
    companion object {
        private fun prefs(context: Context) = context.getSharedPreferences("copy", Context.MODE_PRIVATE)

        /** The Mac chooses a new secret each time it starts the helper. */
        fun saveSecret(context: Context, secret: String): String? {
            if (!HelperLink.isSecret(secret)) return "commandFailed"
            prefs(context).edit().putString("secret", secret).apply()
            return null
        }

        /** Null if the helper isn't running or can't prove itself. Takes a moment, so not on the main thread. */
        fun start(context: Context, onCopy: (String) -> Unit, onEnd: (CopyWatch) -> Unit): CopyWatch? {
            val secret = prefs(context).getString("secret", null) ?: return null
            val socket = HelperLink.connect(CopyLink.PORT) ?: return null
            val input = try {
                DataInputStream(socket.getInputStream()).takeIf {
                    HelperLink.isHelper(it, socket.getOutputStream(), CopyLink.APP, secret) && it.read() == CopyLink.READY
                }
            } catch (_: Exception) {
                null
            }
            if (input == null) {
                runCatching { socket.close() }
                return null
            }
            socket.soTimeout = 0
            val watch = CopyWatch(socket)
            thread(name = "relay-copies") {
                runCatching {
                    while (true) {
                        val size = input.readInt()
                        check(size in 1..CopyLink.LONGEST) { "Not a text" }
                        onCopy(String(ByteArray(size).also(input::readFully)))
                    }
                }
                watch.stop()
                onEnd(watch)
            }
            return watch
        }
    }

    val isRunning get() = !socket.isClosed

    fun stop() { runCatching { socket.close() } }
}
