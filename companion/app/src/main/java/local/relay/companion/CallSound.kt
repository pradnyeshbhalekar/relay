package local.relay.companion

import android.content.Context
import java.io.DataInputStream
import java.net.Socket
import kotlin.concurrent.thread

/** Passes a call's sound between the Mac and [AudioHelper], which must have been started through adb. */
class CallSound private constructor(private val socket: Socket) {
    companion object {
        private fun prefs(context: Context) = context.getSharedPreferences("sound", Context.MODE_PRIVATE)

        /** The Mac chooses a new secret each time it starts the helper. */
        fun saveSecret(context: Context, secret: String): String? {
            if (!HelperLink.isSecret(secret)) return "commandFailed"
            prefs(context).edit().putString("secret", secret).apply()
            return null
        }

        /** Throws [NoHelper] if it isn't running, or another exception if Android refused the sound. */
        fun start(context: Context, onSound: (ByteArray) -> Unit, onEnd: () -> Unit): CallSound {
            val secret = prefs(context).getString("secret", null) ?: throw NoHelper()
            val socket = HelperLink.connect(SoundLink.PORT) ?: throw NoHelper()
            try {
                val input = DataInputStream(socket.getInputStream())
                val output = socket.getOutputStream()
                if (!HelperLink.isHelper(input, output, SoundLink.APP, secret)) throw NoHelper()
                check(input.read() == SoundLink.READY) { "Android refused the sound" }
                socket.soTimeout = 0
                thread(name = "relay-sound") {
                    runCatching {
                        while (true) onSound(ByteArray(SoundLink.PIECE).also(input::readFully))
                    }
                    runCatching { socket.close() }
                    onEnd()
                }
                return CallSound(socket)
            } catch (error: Exception) {
                runCatching { socket.close() }
                throw error
            }
        }
    }

    class NoHelper : Exception()

    fun play(sound: ByteArray) {
        if (sound.size == SoundLink.PIECE) runCatching { socket.getOutputStream().write(sound) }
    }

    fun stop() { runCatching { socket.close() } }
}
