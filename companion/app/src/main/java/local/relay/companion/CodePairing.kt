package local.relay.companion

import android.content.Context
import java.net.InetSocketAddress
import java.net.Socket
import java.security.MessageDigest
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec

/**
 * Pairs with the Mac whose code was scanned. The code holds a one-time secret, which itself never
 * crosses the network: each side only proves that it knows it.
 */
object CodePairing {
    private val format = Regex("relay-pair:1:([0-9a-f]{64}):([0-9]{1,5}):([0-9.,]{7,200})")

    /** Returns null if it worked, or what to tell the user. */
    fun pair(context: Context, code: String): String? {
        val (token, port, addresses) = format.matchEntire(code)?.destructured
            ?: return "That isn't a Relay code. On your Mac, open Relay and click Pair phone."
        val fingerprint = Pairing.fingerprint()
        // The Mac lists every network it's on, and only one of them may be shared with this phone.
        for (address in addresses.split(",")) {
            val answer = runCatching {
                Socket().use { socket ->
                    socket.connect(InetSocketAddress(address, port.toInt()), 3_000)
                    socket.soTimeout = 5_000
                    val line = "$fingerprint ${proof("phone $fingerprint", token)}\n"
                    socket.getOutputStream().apply { write(line.toByteArray()); flush() }
                    val reply = ByteArray(64)
                    val count = socket.getInputStream().readNBytes(reply, 0, 64)
                    String(reply, 0, count)
                }
            }.getOrNull() ?: continue
            val expected = proof("mac $fingerprint", token)
            if (!MessageDigest.isEqual(answer.toByteArray(), expected.toByteArray())) continue
            Pairing.pair(context, token)
            RelayListener.current?.restartServer()
            return null
        }
        return "Couldn't reach your Mac. Check that both are on the same Wi-Fi and the code is still on its screen, " +
            "then scan it again. Guest and office Wi-Fi often stop devices from connecting to each other."
    }

    private fun proof(message: String, token: String): String =
        Mac.getInstance("HmacSHA256").apply { init(SecretKeySpec(token.toByteArray(), "HmacSHA256")) }
            .doFinal(message.toByteArray()).joinToString("") { "%02x".format(it) }
}
