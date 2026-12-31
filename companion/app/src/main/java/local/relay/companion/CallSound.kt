package local.relay.companion

import android.content.Context
import java.io.DataInputStream
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.security.MessageDigest
import kotlin.concurrent.thread

/** Passes a call's sound between the Mac and [AudioHelper], which must have been started through adb. */
class CallSound private constructor(private val socket: Socket) {
    companion object {
        private fun prefs(context: Context) = context.getSharedPreferences("sound", Context.MODE_PRIVATE)

        /** The Mac chooses a new secret each time it starts the helper. */
        fun saveSecret(context: Context, secret: String): String? {
            if (!Regex("[0-9a-f]{64}").matches(secret)) return "commandFailed"
            prefs(context).edit().putString("secret", secret).apply()
            return null
        }

        /** Throws [NoHelper] if it isn't running, or another exception if Android refused the sound. */
        fun start(context: Context, onSound: (ByteArray) -> Unit, onEnd: () -> Unit): CallSound {
            val secret = prefs(context).getString("secret", null) ?: throw NoHelper()
            val socket = Socket()
            try {
                val input = DataInputStream(socket.getInputStreamAfterConnecting())
                val output = socket.getOutputStream()
                val theirs = ByteArray(SoundLink.NONCE).also(input::readFully)
                val mine = SoundLink.nonce()
                output.write(mine + SoundLink.proof(SoundLink.APP, theirs, secret))
                // Another app could be using this port, so the helper has to prove itself too.
                val isHelper = runCatching {
                    val proof = ByteArray(32).also(input::readFully)
                    MessageDigest.isEqual(proof, SoundLink.proof("helper", mine, secret))
                }.getOrDefault(false)
                if (!isHelper) throw NoHelper()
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

        private fun Socket.getInputStreamAfterConnecting(): java.io.InputStream {
            try {
                connect(InetSocketAddress(InetAddress.getByName("127.0.0.1"), SoundLink.PORT), 1_000)
            } catch (_: java.io.IOException) {
                throw NoHelper()
            }
            tcpNoDelay = true
            soTimeout = 5_000
            return getInputStream()
        }
    }

    class NoHelper : Exception()

    fun play(sound: ByteArray) {
        if (sound.size == SoundLink.PIECE) runCatching { socket.getOutputStream().write(sound) }
    }

    fun stop() { runCatching { socket.close() } }
}
