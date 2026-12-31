package local.relay.companion

import android.annotation.SuppressLint
import android.app.Application
import android.app.Instrumentation
import android.content.AttributionSource
import android.content.Context
import android.content.ContextWrapper
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTrack
import android.os.Looper
import android.os.Process
import java.io.DataInputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec
import kotlin.concurrent.thread
import kotlin.system.exitProcess

/** What [AudioHelper] and [CallSound] agree on. Sound is 16 kHz, mono, 16 bit, in pieces of 20 ms. */
object SoundLink {
    const val PORT = 47111
    const val RATE = 16_000
    const val PIECE = 640
    const val READY = 1
    const val NONCE = 32
    /** Raise this when AudioHelper changes, so that one still running from an older version is replaced. */
    const val APP = "app2"

    fun nonce() = ByteArray(NONCE).also { SecureRandom().nextBytes(it) }

    /** Proves that a side knows the secret, without sending it. */
    fun proof(side: String, nonce: ByteArray, secret: String): ByteArray =
        Mac.getInstance("HmacSHA256").apply { init(SecretKeySpec(secret.toByteArray(), "HmacSHA256")) }
            .doFinal(side.toByteArray() + nonce)
}

/**
 * Carries a call's sound in and out of Android. Apps aren't allowed to, but adb's own account is, so
 * Relay on the Mac starts this through adb. It runs until the phone restarts, is only reachable from
 * inside the phone, and only by whoever knows the secret it was started with. Nothing is saved.
 */
object AudioHelper {
    @JvmStatic
    fun main(arguments: Array<String>) {
        try {
            val secret = System.getenv("RELAY_SECRET").orEmpty()
            require(Regex("[0-9a-f]{64}").matches(secret)) { "No secret" }
            val audio = audioManager()
            val server = ServerSocket(SoundLink.PORT, 4, InetAddress.getByName("127.0.0.1"))
            println("Ready")
            while (true) {
                val socket = server.accept()
                thread { runCatching { socket.use { serve(it, secret, audio) } }.onFailure { println("Ended: ${it.cause ?: it}") } }
            }
        } catch (error: Throwable) {
            println("Failed: $error")
            exitProcess(1)
        }
    }

    private fun serve(socket: Socket, secret: String, audio: AudioManager) {
        socket.tcpNoDelay = true
        socket.soTimeout = 2_000
        val input = DataInputStream(socket.getInputStream())
        val output = socket.getOutputStream()
        val mine = SoundLink.nonce()
        output.write(mine)
        val theirs = ByteArray(SoundLink.NONCE).also(input::readFully)
        val proof = ByteArray(32).also(input::readFully)
        if (!MessageDigest.isEqual(proof, SoundLink.proof(SoundLink.APP, mine, secret))) return
        output.write(SoundLink.proof("helper", theirs, secret))

        // These are hidden from apps, and throw if there's no call.
        val format = AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT).setSampleRate(SoundLink.RATE)
        val record = AudioManager::class.java
            .getMethod("getCallDownlinkExtractionAudioRecord", AudioFormat::class.java)
            .invoke(audio, format.setChannelMask(AudioFormat.CHANNEL_IN_MONO).build()) as AudioRecord
        try {
            val track = AudioManager::class.java
                .getMethod("getCallUplinkInjectionAudioTrack", AudioFormat::class.java)
                .invoke(audio, format.setChannelMask(AudioFormat.CHANNEL_OUT_MONO).build()) as AudioTrack
            try {
                record.startRecording()
                track.play()
                check(record.recordingState == AudioRecord.RECORDSTATE_RECORDING) { "Android didn't start the sound" }
                output.write(SoundLink.READY)
                println("Sound started")
                socket.soTimeout = 0
                thread {
                    // Android releases both when the call ends, which ends this too.
                    runCatching {
                        val piece = ByteArray(SoundLink.PIECE)
                        val meter = SoundMeter("From the call")
                        while (true) {
                            val count = record.read(piece, 0, piece.size)
                            if (count <= 0) break
                            meter.add(piece, count)
                            output.write(piece, 0, count)
                        }
                    }
                    runCatching { socket.close() }
                }
                val waiting = WaitingSound()
                thread {
                    runCatching {
                        while (true) {
                            // Waits for room, so nothing is lost while Android is busy.
                            if (track.write(waiting.next() ?: break, 0, SoundLink.PIECE, AudioTrack.WRITE_BLOCKING) < 0) break
                        }
                    }
                    runCatching { socket.close() }
                }
                try {
                    val meter = SoundMeter("To the call")
                    while (true) {
                        val piece = ByteArray(SoundLink.PIECE).also(input::readFully)
                        meter.add(piece, piece.size)
                        waiting.add(piece)
                    }
                } finally {
                    waiting.close()
                    println("Late ${waiting.late}, skipped ${waiting.skipped}")
                }
            } finally {
                runCatching { track.release() }
            }
        } finally {
            runCatching { record.release() }
        }
    }

    /** Android checks which app is asking, so this has to introduce itself as adb's account. */
    @SuppressLint("PrivateApi", "DiscouragedPrivateApi")
    private fun audioManager(): AudioManager {
        @Suppress("DEPRECATION")
        Looper.prepareMainLooper()
        val activityThread = Class.forName("android.app.ActivityThread")
        val current = activityThread.getMethod("systemMain").invoke(null)
        val system = activityThread.getMethod("getSystemContext").invoke(current) as Context
        val shell = ShellContext(system)
        activityThread.getDeclaredField("mInitialApplication").apply { isAccessible = true }
            .set(current, Instrumentation.newApplication(Application::class.java, shell))
        return AudioManager::class.java.getDeclaredConstructor(Context::class.java)
            .apply { isAccessible = true }.newInstance(shell)
    }

    private class ShellContext(base: Context) : ContextWrapper(base) {
        override fun getPackageName() = "com.android.shell"
        override fun getOpPackageName() = "com.android.shell"
        override fun getAttributionSource(): AttributionSource =
            AttributionSource.Builder(Process.myUid()).setPackageName("com.android.shell").build()
        override fun getApplicationContext(): Context = this
        override fun createPackageContext(name: String, flags: Int): Context = this
    }
}

/**
 * Holds a little of the Mac's sound, so that a piece that comes late over Wi-Fi isn't heard as a gap.
 * It starts with 60 ms, and skips the oldest beyond 200 ms so that a slow network can't add a growing delay.
 */
@Suppress("PLATFORM_CLASS_MAPPED_TO_KOTLIN")
class WaitingSound {
    private val pieces = ArrayDeque<ByteArray>()
    private var filling = true
    private var closed = false
    var late = 0
        private set
    var skipped = 0
        private set

    @Synchronized
    fun add(piece: ByteArray) {
        pieces.addLast(piece)
        while (pieces.size > 10) {
            pieces.removeFirst()
            skipped++
        }
        if (pieces.size >= 3) filling = false
        (this as Object).notifyAll()
    }

    /** Waits for the next piece. Null once closed. */
    @Synchronized
    fun next(): ByteArray? {
        if (pieces.isEmpty() && !filling) {
            filling = true
            late++
        }
        while (filling && !closed) (this as Object).wait()
        return if (closed) null else pieces.removeFirst()
    }

    @Synchronized
    fun close() {
        closed = true
        (this as Object).notifyAll()
    }
}

/** Prints how loud the sound is every 5 seconds, to find problems. Never the sound itself. */
class SoundMeter(private val name: String) {
    private var power = 0.0
    private var samples = 0

    fun add(piece: ByteArray, count: Int) {
        for (index in 0 until count - 1 step 2) {
            val sample = ((piece[index + 1].toInt() shl 8) or (piece[index].toInt() and 0xff)) / 32768.0
            power += sample * sample
            samples++
        }
        if (samples < SoundLink.RATE * 5) return
        println("$name: ${(10 * kotlin.math.log10(power / samples + 1e-12)).toInt()} dB")
        power = 0.0
        samples = 0
    }
}
