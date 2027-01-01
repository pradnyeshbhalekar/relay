package local.relay.companion

import android.annotation.SuppressLint
import android.app.Application
import android.app.Instrumentation
import android.content.AttributionSource
import android.content.Context
import android.content.ContextWrapper
import android.os.Looper
import android.os.Process
import java.io.DataInputStream
import java.io.IOException
import java.io.OutputStream
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.security.MessageDigest
import java.security.SecureRandom
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/**
 * How Relay and the helpers that the Mac starts through adb find out that it's really each other. Both know a secret,
 * which is never sent, and both only listen inside the phone.
 */
object HelperLink {
    private const val NONCE = 32
    private val secrets = Regex("[0-9a-f]{64}")

    fun isSecret(text: String) = secrets.matches(text)

    /** In a helper, with the secret it was started with. [app] is the name and version that Relay has to give. */
    fun isRelay(input: DataInputStream, output: OutputStream, app: String, secret: String): Boolean {
        val mine = nonce()
        output.write(mine)
        val theirs = ByteArray(NONCE).also(input::readFully)
        val proof = ByteArray(32).also(input::readFully)
        if (!MessageDigest.isEqual(proof, proof(app, mine, secret))) return false
        output.write(proof("helper", theirs, secret))
        return true
    }

    /** In Relay. Another app could be using the port, so the helper has to prove itself too. */
    fun isHelper(input: DataInputStream, output: OutputStream, app: String, secret: String): Boolean {
        val theirs = ByteArray(NONCE).also(input::readFully)
        val mine = nonce()
        output.write(mine + proof(app, theirs, secret))
        return runCatching {
            val proof = ByteArray(32).also(input::readFully)
            MessageDigest.isEqual(proof, proof("helper", mine, secret))
        }.getOrDefault(false)
    }

    /** Null if nothing listens there. */
    fun connect(port: Int): Socket? {
        val socket = Socket()
        return try {
            socket.connect(InetSocketAddress(InetAddress.getByName("127.0.0.1"), port), 1_000)
            socket.tcpNoDelay = true
            socket.soTimeout = 5_000
            socket
        } catch (_: IOException) {
            runCatching { socket.close() }
            null
        }
    }

    private fun nonce() = ByteArray(NONCE).also { SecureRandom().nextBytes(it) }

    /** Proves that a side knows the secret, without sending it. */
    private fun proof(side: String, nonce: ByteArray, secret: String): ByteArray =
        Mac.getInstance("HmacSHA256").apply { init(SecretKeySpec(secret.toByteArray(), "HmacSHA256")) }
            .doFinal(side.toByteArray() + nonce)
}

/** Android checks which app is asking, so a helper has to introduce itself as adb's account. */
object AdbAccount {
    @SuppressLint("PrivateApi", "DiscouragedPrivateApi")
    fun context(): Context {
        @Suppress("DEPRECATION")
        Looper.prepareMainLooper()
        val activityThread = Class.forName("android.app.ActivityThread")
        val current = activityThread.getMethod("systemMain").invoke(null)
        val system = activityThread.getMethod("getSystemContext").invoke(current) as Context
        val shell = ShellContext(system)
        activityThread.getDeclaredField("mInitialApplication").apply { isAccessible = true }
            .set(current, Instrumentation.newApplication(Application::class.java, shell))
        return shell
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
