package local.relay.companion

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.Mac
import javax.crypto.spec.SecretKeySpec
import javax.net.ssl.KeyManagerFactory
import javax.net.ssl.SSLContext
import javax.security.auth.x500.X500Principal

/** Which Mac may connect, and the certificate that proves this phone's identity to it. */
object Pairing {
    private const val ALIAS = "relay"

    private fun prefs(context: Context) = context.getSharedPreferences("pairing", Context.MODE_PRIVATE)

    fun isPaired(context: Context) = prefs(context).contains("token")

    /** Saves only a hash of the Mac's token. */
    fun pair(context: Context, token: String) {
        prefs(context).edit().putString("token", sha256(token.toByteArray())).commit()
    }

    fun unpair(context: Context) {
        prefs(context).edit().clear().commit()
        Recent.clear(context)
    }

    fun accepts(context: Context, token: String): Boolean {
        val saved = prefs(context).getString("token", null) ?: return false
        return MessageDigest.isEqual(saved.toByteArray(), sha256(token.toByteArray()).toByteArray())
    }

    /** Where to reach the Mac while it isn't on this network. Empty turns it off. True if this changed it. */
    fun setOnline(context: Context, url: String): Boolean {
        val allowed = url.takeIf { it.startsWith("wss://") && it.length <= 200 }.orEmpty()
        if (allowed == prefs(context).getString("online", "")) return false
        prefs(context).edit().putString("online", allowed).apply()
        return true
    }

    fun onlineTarget(context: Context): OnlineLink.Target? {
        val url = prefs(context).getString("online", null)?.ifEmpty { null } ?: return null
        val hash = prefs(context).getString("token", null) ?: return null
        return OnlineLink.Target(url, onlineKey(hash))
    }

    /** The Mac makes the same one. */
    fun onlineKey(tokenHash: String): String =
        Mac.getInstance("HmacSHA256").apply { init(SecretKeySpec(tokenHash.toByteArray(), "HmacSHA256")) }
            .doFinal("relay online 1".toByteArray()).joinToString("") { "%02x".format(it) }

    fun fingerprint(): String = sha256(keyStore().getCertificate(ALIAS).encoded)

    fun sslContext(): SSLContext {
        val keys = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm())
        keys.init(keyStore(), null)
        return SSLContext.getInstance("TLS").apply { init(keys.keyManagers, null, null) }
    }

    /** The private key is made inside Android's key store and can't be copied off the phone. */
    @Synchronized
    private fun keyStore(): KeyStore {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        if (!store.containsAlias(ALIAS)) {
            val spec = KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_SIGN)
                .setDigests(
                    KeyProperties.DIGEST_NONE, KeyProperties.DIGEST_SHA256,
                    KeyProperties.DIGEST_SHA384, KeyProperties.DIGEST_SHA512)
                .setCertificateSubject(X500Principal("CN=Relay"))
                .build()
            KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_EC, "AndroidKeyStore")
                .apply { initialize(spec) }.generateKeyPair()
        }
        return store
    }

    private fun sha256(data: ByteArray) =
        MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) }
}
