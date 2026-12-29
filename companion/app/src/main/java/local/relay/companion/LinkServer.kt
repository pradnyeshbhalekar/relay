package local.relay.companion

import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import org.json.JSONObject
import java.io.InputStream
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.Executors
import java.util.concurrent.Semaphore
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

/**
 * Waits for the paired Mac on the local network. Messages are lines of JSON inside TLS.
 * Nothing is sent until the Mac has shown its token.
 */
class LinkServer(private val listener: RelayListener) {
    private class Client(val socket: Socket) {
        var chosen = emptySet<String>()
        var lastSnapshot = ""
        var lastCalls = ""
        var lastStatus = ""
        var lastContacts = ""
        /** Texts are only sent while the Messages tab is open on the Mac. */
        var wantsTexts = false
        val sentApps = mutableSetOf<String>()
    }

    private val nsd = listener.getSystemService(NsdManager::class.java)
    /** All sending happens here, one message at a time. */
    private val sender = Executors.newSingleThreadScheduledExecutor()
    private val updatePending = AtomicBoolean()
    private val contactsPending = AtomicBoolean()
    private val textsPending = AtomicBoolean()
    private val openConnections = Semaphore(4)
    @Volatile private var serverSocket: ServerSocket? = null
    @Volatile private var client: Client? = null
    @Volatile private var stopped = false

    val isMacConnected get() = client != null

    private val registration = object : NsdManager.RegistrationListener {
        override fun onServiceRegistered(info: NsdServiceInfo) {}
        override fun onRegistrationFailed(info: NsdServiceInfo, error: Int) {}
        override fun onServiceUnregistered(info: NsdServiceInfo) {}
        override fun onUnregistrationFailed(info: NsdServiceInfo, error: Int) {}
    }

    fun start() {
        thread(name = "relay-server") {
            try {
                val server = Pairing.sslContext().serverSocketFactory.createServerSocket(0)
                serverSocket = server
                if (stopped) return@thread server.close()
                nsd.registerService(NsdServiceInfo().apply {
                    serviceName = "Relay-" + Pairing.fingerprint().take(8)
                    serviceType = "_relay._tcp"
                    port = server.localPort
                }, NsdManager.PROTOCOL_DNS_SD, registration)
                while (!stopped) {
                    val socket = server.accept()
                    if (!openConnections.tryAcquire()) { socket.close(); continue }
                    thread(name = "relay-client") {
                        try { serve(socket) } catch (_: Exception) {} finally {
                            openConnections.release()
                            runCatching { socket.close() }
                        }
                    }
                }
            } catch (_: Exception) {
                // Closing the socket in stop() ends up here.
            }
        }
    }

    fun stop() {
        stopped = true
        runCatching { nsd.unregisterService(registration) }
        runCatching { serverSocket?.close() }
        runCatching { client?.socket?.close() }
        client = null
        sender.shutdownNow()
    }

    /** Groups bursts of changes into one update. */
    fun notificationsChanged() {
        if (client == null || !updatePending.compareAndSet(false, true)) return
        runCatching {
            sender.schedule({ updatePending.set(false); sendSnapshot() }, 200, TimeUnit.MILLISECONDS)
        }.onFailure { updatePending.set(false) }
    }

    /** Sent right away, because someone may be waiting for an answer. */
    fun callsChanged() {
        val me = client ?: return
        runCatching { sender.execute { sendCalls(me) } }
    }

    fun statusChanged() {
        val me = client ?: return
        runCatching { sender.execute { sendStatus(me) } }
    }

    fun openOnMac(link: String): Boolean {
        val me = client ?: return false
        send(me, JSONObject().put("type", "link").put("link", link))
        return true
    }

    fun callMissed(number: String) {
        client?.let { send(it, JSONObject().put("type", "missed").put("number", number)) }
    }

    /** Syncing changes contacts many times in a row, so this waits a little. */
    fun contactsChanged() {
        if (client == null || !contactsPending.compareAndSet(false, true)) return
        runCatching {
            sender.schedule({ contactsPending.set(false); client?.let(::sendContacts) }, 2, TimeUnit.SECONDS)
        }.onFailure { contactsPending.set(false) }
    }

    fun textsChanged() {
        if (client?.wantsTexts != true || !textsPending.compareAndSet(false, true)) return
        runCatching {
            sender.schedule({ textsPending.set(false); client?.let(::sendTexts) }, 500, TimeUnit.MILLISECONDS)
        }.onFailure { textsPending.set(false) }
    }

    private fun serve(socket: Socket) {
        socket.soTimeout = 5_000
        val input = socket.getInputStream().buffered()
        val first = JSONObject(readLine(input) ?: return)
        if (first.optString("type") != "auth" || !Pairing.accepts(listener, first.optString("token"))) return

        // The Mac checks in every 20 seconds.
        socket.soTimeout = 60_000
        val me = Client(socket)
        client?.let { old -> runCatching { old.socket.close() } }
        client = me
        sender.execute { sendCalls(me); sendStatus(me); sendContacts(me) }
        try {
            while (!stopped) {
                val message = JSONObject(readLine(input) ?: break)
                when (message.optString("type")) {
                    "choose" -> {
                        val apps = message.getJSONArray("apps")
                        val chosen = (0 until apps.length()).map { apps.getString(it) }.toSet()
                        sender.execute { me.chosen = chosen; me.lastSnapshot = ""; sendSnapshot() }
                    }
                    "reply" -> {
                        val text = message.getString("text").take(4000)
                        val error = if (text.isBlank()) "The reply was empty." else
                            listener.reply(message.getString("key"), message.getString("conversation"), text)
                        confirm(me, message, error)
                    }
                    "dial" -> confirm(me, message, attempt { listener.dial(message.getString("number")) })
                    "answer" -> confirm(me, message, attempt { CallService.answer(message.getString("call")) })
                    "decline" -> confirm(me, message, attempt { CallService.decline(message.getString("call")) })
                    "hangUp" -> confirm(me, message, attempt { CallService.hangUp(message.getString("call")) })
                    "ring" -> confirm(me, message, attempt {
                        if (message.getBoolean("on")) Alerts.ring(listener) else { Alerts.stopRinging(listener); null }
                    })
                    "link" -> confirm(me, message, attempt { Alerts.showLink(listener, message.getString("link")) })
                    "mute" -> confirm(me, message, attempt { CallService.setMuted(message.getBoolean("on")) })
                    "speaker" -> {
                        val error = attempt {
                            CallService.setSpeaker(message.getBoolean("on")) { confirm(me, message, it) }
                            null
                        }
                        if (error != null) confirm(me, message, error)
                    }
                    "texts" -> sender.execute { me.wantsTexts = message.getBoolean("open"); sendTexts(me) }
                    "sendText" -> {
                        val error = attempt {
                            Texts.send(listener, message.getString("number"), message.getString("text")) {
                                confirm(me, message, it)
                            }
                            null
                        }
                        // Otherwise the network's answer is passed on when it comes.
                        if (error != null) confirm(me, message, error)
                    }
                    "contacts" -> sender.execute { me.lastContacts = ""; sendContacts(me) }
                    "ping" -> send(me, JSONObject().put("type", "pong"))
                }
            }
        } finally {
            if (client === me) client = null
        }
    }

    private fun sendSnapshot() {
        val me = client ?: return
        runCatching {
            val snapshot = listener.snapshot(me.chosen)
            val text = snapshot.toString()
            if (text == me.lastSnapshot) return
            val apps = snapshot.getJSONArray("apps")
            for (app in (0 until apps.length()).map { apps.getString(it) } + me.chosen) {
                if (me.sentApps.add(app)) listener.appInfo(app)?.let { write(me, it.toString()) }
            }
            write(me, text)
            me.lastSnapshot = text
        }.onFailure { runCatching { me.socket.close() } }
    }

    private fun sendCalls(me: Client) {
        runCatching {
            val text = listener.calls().toString()
            if (text != me.lastCalls) { write(me, text); me.lastCalls = text }
        }.onFailure { runCatching { me.socket.close() } }
    }

    private fun sendStatus(me: Client) {
        runCatching {
            val text = listener.status().toString()
            if (text != me.lastStatus) { write(me, text); me.lastStatus = text }
        }.onFailure { runCatching { me.socket.close() } }
    }

    private fun sendContacts(me: Client) {
        // A failed read shouldn't cost the connection, so only sending can close it.
        val text = runCatching { listener.contacts().toString() }.getOrNull() ?: return
        if (text == me.lastContacts) return
        runCatching { write(me, text); me.lastContacts = text }.onFailure { runCatching { me.socket.close() } }
    }

    private fun sendTexts(me: Client) {
        if (!me.wantsTexts) return
        val text = runCatching { Texts.latest(listener) }
            .getOrElse { JSONObject().put("type", "texts").put("failed", true) }.toString()
        runCatching { write(me, text) }.onFailure { runCatching { me.socket.close() } }
    }

    private fun attempt(action: () -> String?): String? = try { action() } catch (_: Exception) { "commandFailed" }

    private fun confirm(to: Client, request: JSONObject, error: String?) =
        send(to, JSONObject().put("type", "done").put("id", request.getString("id"))
            .put("error", error ?: JSONObject.NULL))

    private fun send(to: Client, message: JSONObject) {
        // The result of a text can arrive after the server stopped.
        runCatching {
            sender.execute { runCatching { write(to, message.toString()) }.onFailure { runCatching { to.socket.close() } } }
        }
    }

    private fun write(to: Client, line: String) {
        to.socket.getOutputStream().apply { write((line + "\n").toByteArray()); flush() }
    }

    private fun readLine(input: InputStream): String? {
        val line = java.io.ByteArrayOutputStream()
        while (true) {
            val byte = input.read()
            if (byte == -1) return null
            if (byte == '\n'.code) return line.toString(Charsets.UTF_8)
            check(line.size() < 65_536) { "Message too long" }
            line.write(byte)
        }
    }
}
