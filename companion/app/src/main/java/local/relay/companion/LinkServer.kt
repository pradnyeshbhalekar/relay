package local.relay.companion

import android.content.ClipData
import android.content.ClipDescription
import android.content.ClipboardManager
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.PersistableBundle
import android.util.Base64
import org.json.JSONObject
import java.io.InputStream
import java.net.NetworkInterface
import java.net.ServerSocket
import java.net.Socket
import java.util.UUID
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.Semaphore
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.concurrent.thread

/**
 * Waits for the paired Mac, on the local network or through [OnlineLink]. Messages are lines of JSON inside TLS.
 * Nothing is sent until the Mac has shown its token.
 */
class LinkServer(private val listener: RelayListener) {
    private companion object { const val CHUNK = 262_144; const val USUAL_PORT = 47110 }

    private class Client(val socket: Socket) {
        /** Through [OnlineLink], which is the only thing on this phone that connects here. */
        val isAway = socket.inetAddress.isLoopbackAddress
        var chosen = emptySet<String>()
        var lastSnapshot = ""
        var lastCalls = ""
        var lastStatus = ""
        var lastContacts = ""
        /** From an earlier connection, so they needn't be sent again over mobile data. */
        var knowsContacts = false
        /** Texts are only sent while the Mac shows them or looks for login codes. */
        var wantsTexts = false
        val sentApps = mutableSetOf<String>()
        /** The Mac also forgets pictures that the latest snapshot doesn't use. */
        val sentPictures = mutableSetOf<String>()
        @Volatile var mac: MacInfo? = null
        /** What this phone asked the Mac to do and hasn't heard back about. */
        val questions = ConcurrentHashMap<String, CompletableFuture<Boolean>>()
        @Volatile var isClosed = false
    }

    private val nsd = listener.getSystemService(NsdManager::class.java)
    /** All sending happens here, one message at a time. */
    private val sender = Executors.newSingleThreadScheduledExecutor()
    /** One file at a time, away from [sender] so that calls and messages pass between the pieces. */
    private val outgoing = Executors.newSingleThreadExecutor()
    private val updatePending = AtomicBoolean()
    private val contactsPending = AtomicBoolean()
    private val textsPending = AtomicBoolean()
    private val openConnections = Semaphore(4)
    @Volatile private var serverSocket: ServerSocket? = null
    @Volatile private var client: Client? = null
    @Volatile private var stopped = false

    private val online = OnlineLink({ serverSocket?.localPort }, ::onlineTarget)

    /** Only while the Mac isn't on this network, and never at the cost of the last bit of battery. */
    private fun onlineTarget(): OnlineLink.Target? {
        if (stopped || client?.isAway == false || !listener.hasPowerForOnline) return null
        return Pairing.onlineTarget(listener)
    }

    fun updateOnline() = online.update()

    fun networkChanged() {
        online.networkChanged()
        networkLost()
    }

    /** A connection from a network that's gone would otherwise take a minute to time out. */
    fun networkLost() {
        client?.takeIf { !it.isAway && NetworkInterface.getByInetAddress(it.socket.localAddress) == null }?.let {
            client = null
            thread(name = "relay-lost") { runCatching { it.socket.close() } }
            online.update()
        }
        statusChanged()
    }

    val isMacConnected get() = client != null
    val isMacAway get() = client?.isAway == true
    val mac get() = client?.mac

    @Volatile private var registration: NsdManager.RegistrationListener? = null

    private inner class Registration(private val port: Int) : NsdManager.RegistrationListener {
        override fun onServiceRegistered(info: NsdServiceInfo) {}
        override fun onRegistrationFailed(info: NsdServiceInfo, error: Int) {
            runCatching { sender.schedule({ if (!stopped && registration === this) announce(port) }, 30, TimeUnit.SECONDS) }
        }
        override fun onServiceUnregistered(info: NsdServiceInfo) {}
        override fun onUnregistrationFailed(info: NsdServiceInfo, error: Int) {}
    }

    fun start() {
        thread(name = "relay-server") {
            while (!stopped) {
                // Closing the socket in stop() ends this. After any other problem it starts again.
                runCatching { listen() }
                runCatching { serverSocket?.close() }
                hide()
                if (!stopped) Thread.sleep(5_000)
            }
        }
    }

    private fun listen() {
        val server = open()
        serverSocket = server
        if (stopped) return
        online.update()
        // The Mac can also use the phone's last address, so this isn't worth stopping for.
        runCatching { announce(server.localPort) }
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
    }

    /** Always the same port if possible, so the Mac can connect without looking for it. */
    private fun open(): ServerSocket {
        val factory = Pairing.sslContext().serverSocketFactory
        repeat(10) {
            runCatching { return factory.createServerSocket(USUAL_PORT) }
            // The previous server may still be closing.
            Thread.sleep(300)
        }
        return factory.createServerSocket(0)
    }

    private fun announce(port: Int) {
        val new = Registration(port)
        registration = new
        nsd.registerService(NsdServiceInfo().apply {
            serviceName = "Relay-" + Pairing.fingerprint().take(8)
            serviceType = "_relay._tcp"
            this.port = port
        }, NsdManager.PROTOCOL_DNS_SD, new)
    }

    private fun hide() {
        registration?.let { runCatching { nsd.unregisterService(it) } }
        registration = null
    }

    fun stop() {
        stopped = true
        online.stop()
        hide()
        val sockets = listOfNotNull(serverSocket, client?.socket)
        client = null
        // Saying goodbye to the Mac uses the network, which Android forbids on the screen's thread.
        thread(name = "relay-stop") { sockets.forEach { runCatching { it.close() } } }.join(1_000)
        sender.shutdownNow()
        // Files still waiting fail by themselves, which also closes them.
        outgoing.shutdown()
    }

    /** Groups bursts of changes into one update. */
    fun notificationsChanged() {
        online.checkSoon()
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

    fun copyOnMac(text: String, done: (Boolean) -> Unit) = inTurn({ done(false) }) { me ->
        val isDone = ask(me, JSONObject().put("type", "clipboard").put("text", text))
        if (isDone) Recent.add(listener, file = null, isFromMac = false)
        done(isDone)
    }

    /** Doesn't wait its turn, because a big file could be on its way. */
    fun ringMac(isOn: Boolean, done: (Boolean) -> Unit) {
        val me = client?.takeIf { it.mac?.canRing == true } ?: return done(false)
        thread(name = "relay-ring") { done(ask(me, JSONObject().put("type", "ringMac").put("on", isOn), seconds = 10)) }
    }

    /** Reports how many of the files the Mac has saved. */
    fun sendFiles(files: List<OutgoingFile>, done: (Int) -> Unit) = inTurn({
        files.forEach { runCatching { it.stream.close() } }
        done(0)
    }) { me ->
        if (me.isAway) {
            files.forEach { runCatching { it.stream.close() } }
            return@inTurn done(0)
        }
        done(files.count { file ->
            runCatching { file.stream.use { sendFile(me, file.name, it) } }.getOrDefault(false)
                .also { if (it) Recent.add(listener, file.name, isFromMac = false) }
        })
    }

    private fun inTurn(failed: () -> Unit, action: (Client) -> Unit) {
        val me = client ?: return failed()
        runCatching { outgoing.execute { action(me) } }.onFailure { failed() }
    }

    private fun sendFile(me: Client, name: String, stream: InputStream): Boolean {
        val id = UUID.randomUUID().toString()
        fun message(type: String) = JSONObject().put("type", type).put("file", id)
        if (!ask(me, message("fileStart").put("name", name))) return false
        var isSaved = false
        try {
            val buffer = ByteArray(CHUNK)
            var size = 0L
            while (true) {
                val count = stream.readNBytes(buffer, 0, CHUNK)
                if (count == 0) break
                val data = Base64.encodeToString(buffer, 0, count, Base64.NO_WRAP)
                if (!ask(me, message("fileChunk").put("data", data))) return false
                size += count
            }
            // The first time, macOS asks whether Relay may use Downloads.
            isSaved = ask(me, message("fileEnd").put("size", size), seconds = 120)
            return isSaved
        } finally {
            if (!isSaved) send(me, message("fileCancel"))
        }
    }

    /** Waits for the Mac's answer. False if it refused, didn't answer or disconnected. */
    private fun ask(me: Client, message: JSONObject, seconds: Long = 30): Boolean {
        val id = UUID.randomUUID().toString()
        val answer = CompletableFuture<Boolean>()
        me.questions[id] = answer
        return try {
            if (me.isClosed) return false
            send(me, message.put("id", id))
            answer.get(seconds, TimeUnit.SECONDS)
        } catch (_: Exception) {
            false
        } finally {
            me.questions.remove(id)
        }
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

        // At home the Mac checks in every 10 seconds. OnlineLink closes its own.
        socket.soTimeout = if (socket.inetAddress.isLoopbackAddress) 0 else 60_000
        // Call sound is many small messages that mustn't wait for each other.
        socket.tcpNoDelay = true
        val me = Client(socket)
        first.optJSONObject("knows")?.let { knows ->
            val apps = knows.optJSONArray("apps")
            for (i in 0 until (apps?.length() ?: 0)) me.sentApps.add(apps!!.getString(i))
            me.knowsContacts = knows.optBoolean("contacts")
        }
        client?.let { old -> runCatching { old.socket.close() } }
        client = me
        online.update()
        sender.execute { sendCalls(me); sendStatus(me); if (!me.knowsContacts) sendContacts(me) }
        var incoming: IncomingFile? = null
        var sound: CallSound? = null
        var soundSession = ""
        fun incoming(message: JSONObject) = incoming?.takeIf { it.id == message.getString("file") }
        try {
            while (!stopped) {
                val message = JSONObject(readLine(input, limit = 1_000_000) ?: break)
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
                    "clipboard" -> confirm(me, message, attempt {
                        copy(message.getString("text"), message.optBoolean("secret"))
                        Recent.add(listener, file = null, isFromMac = true)
                        null
                    })
                    "fileStart" -> confirm(me, message, if (me.isAway) "homeOnly" else saving {
                        incoming?.discard()
                        incoming = null
                        incoming = IncomingFile(listener, message.getString("file"), message.getString("name"))
                    })
                    "fileChunk" -> confirm(me, message, saving {
                        incoming(message)!!.add(Base64.decode(message.getString("data"), Base64.DEFAULT))
                    })
                    "fileEnd" -> confirm(me, message, saving {
                        val file = incoming(message)!!
                        file.finish(message.getLong("size"))
                        incoming = null
                        Recent.add(listener, file.name, isFromMac = true)
                    })
                    "fileCancel" -> if (incoming(message) != null) { incoming?.discard(); incoming = null }
                    "done" -> me.questions.remove(message.getString("id"))?.complete(message.isNull("error"))
                    "soundSecret" -> confirm(me, message, attempt {
                        CallSound.saveSecret(listener, message.getString("secret"))
                    })
                    "soundStart" -> {
                        val session = message.getString("session")
                        soundSession = session
                        sound?.stop()
                        sound = null
                        confirm(me, message, if (me.isAway) "homeOnly" else try {
                            sound = CallSound.start(listener, onSound = {
                                send(me, JSONObject().put("type", "sound")
                                    .put("data", Base64.encodeToString(it, Base64.NO_WRAP)))
                            }, onEnd = { send(me, JSONObject().put("type", "soundEnded").put("session", session)) })
                            null
                        } catch (_: CallSound.NoHelper) {
                            "soundHelperMissing"
                        } catch (_: Exception) {
                            "soundRefused"
                        })
                    }
                    "sound" -> sound?.play(Base64.decode(message.getString("data"), Base64.DEFAULT))
                    "soundStop" -> if (message.getString("session") == soundSession) { sound?.stop(); sound = null }
                    "mute" -> confirm(me, message, attempt { CallService.setMuted(message.getBoolean("on")) })
                    "hold" -> confirm(me, message, attempt {
                        CallService.setHold(message.getString("call"), message.getBoolean("on"))
                    })
                    "tone" -> confirm(me, message, attempt {
                        CallService.playTone(message.getString("call"), message.getString("key"))
                    })
                    "output" -> {
                        val error = attempt {
                            CallService.setOutput(message.getString("output")) { confirm(me, message, it) }
                            null
                        }
                        if (error != null) confirm(me, message, error)
                    }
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
                    "mac" -> {
                        me.mac = MacInfo.from(message)
                        // An older Mac doesn't say.
                        if (message.has("online") && Pairing.setOnline(listener, message.getString("online"))) online.update()
                    }
                    "contacts" -> sender.execute { me.lastContacts = ""; sendContacts(me) }
                    "ping" -> send(me, JSONObject().put("type", "pong"))
                }
            }
        } finally {
            if (client === me) { client = null; if (!stopped) macLeft() }
            incoming?.discard()
            sound?.stop()
            me.isClosed = true
            me.questions.values.forEach { it.complete(false) }
        }
    }

    /** Waits a little, because a Mac on the same network is usually back at once. */
    private fun macLeft() {
        runCatching { sender.schedule({ online.update() }, 20, TimeUnit.SECONDS) }
    }

    private fun sendSnapshot() {
        val me = client ?: return
        runCatching {
            val snapshot = listener.snapshot(me.chosen) ?: return
            val text = snapshot.toString()
            if (text == me.lastSnapshot) return
            val apps = snapshot.getJSONArray("apps")
            for (app in (0 until apps.length()).map { apps.getString(it) } + me.chosen) {
                if (me.sentApps.add(app)) listener.appInfo(app)?.let { write(me, it.toString()) }
            }
            val items = snapshot.getJSONArray("items")
            val used = (0 until items.length()).map { items.getJSONObject(it) }
                .filter { !it.isNull("picture") }.map { it.getString("picture") }.toSet()
            for (id in used - me.sentPictures) {
                val picture = listener.pictures.withId(id) ?: continue
                write(me, JSONObject().put("type", "picture").put("id", id).put("icon", picture.png).toString())
            }
            write(me, text)
            me.sentPictures.clear()
            me.sentPictures.addAll(used)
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

    private fun saving(action: () -> Unit): String? = try { action(); null } catch (_: Exception) { "fileNotSaved" }

    /** Android lets background apps write to the clipboard, but not read it. */
    private fun copy(text: String, isSecret: Boolean) {
        val clip = ClipData.newPlainText("From your Mac", text)
        // Keeps passwords out of the preview Android shows.
        if (isSecret) clip.description.extras =
            PersistableBundle().apply { putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true) }
        listener.getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
    }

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

    private fun readLine(input: InputStream, limit: Int = 65_536): String? {
        val line = java.io.ByteArrayOutputStream()
        while (true) {
            val byte = input.read()
            if (byte == -1) return null
            if (byte == '\n'.code) return line.toString(Charsets.UTF_8)
            check(line.size() < limit) { "Message too long" }
            line.write(byte)
        }
    }
}
