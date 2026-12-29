package local.relay.companion

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.MessageDigest
import javax.net.ssl.KeyManagerFactory
import javax.net.ssl.SSLContext
import javax.security.auth.x500.X500Principal

/** Which Mac may connect, and the certificate that proves this phone's identity to it. */
object Pairing {
    private const val ALIAS = "relay"

    private fun prefs(context: Context) = context.getSharedPreferences("pairing", Context.MODE_PRIVATE)

    fun isPaired(context: Context) = prefs(context).contains("token")

    /** Saves only a hash of the Mac's token, and returns this phone's certificate fingerprint. */
    fun pair(context: Context, token: String): String {
        prefs(context).edit().putString("token", sha256(token.toByteArray())).commit()
        return fingerprint()
    }

    fun unpair(context: Context) {
        prefs(context).edit().clear().commit()
    }

    fun accepts(context: Context, token: String): Boolean {
        val saved = prefs(context).getString("token", null) ?: return false
        return MessageDigest.isEqual(saved.toByteArray(), sha256(token.toByteArray()).toByteArray())
    }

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

/** Relay on the Mac pairs through adb, which you've already approved on this phone. */
class PairReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val token = intent.getStringExtra("token") ?: return
        if (!Regex("[0-9a-f]{64}").matches(token)) return
        setResult(1, Pairing.pair(context, token), null)
        RelayListener.current?.restartServer()
    }
}
