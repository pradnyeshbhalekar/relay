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
        /** Whether the Mac was told that its controls are on this phone's screen. */
        var isWatched = false
        /** Whether the Mac was told that this phone shows a card for what it plays. */
        var hasCard = false
        @Volatile var watches: Watches? = null
        @Volatile var touches: TouchQueue? = null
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
    /** The Mac takes one file at a time. The first in this line is being sent, and each gets true when it's next. */
    private val line = ArrayDeque<CompletableFuture<Boolean>>()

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

    /** A permission may have been turned on or off. */
    fun accessChanged() {
        statusChanged()
        client?.watches?.accessChanged()
        macWatchChanged()
    }

    fun openOnMac(link: String): Boolean {
        val me = client ?: return false
        send(me, JSONObject().put("type", "link").put("link", link))
        return true
    }

    /** Doesn't wait for files, which can take a while. */
    fun copyOnMac(text: String, done: (Boolean) -> Unit) {
        val me = client ?: return done(false)
        thread(name = "relay-copy") {
            val isDone = ask(me, JSONObject().put("type", "clipboard").put("text", text))
            if (isDone) Recent.add(listener, file = null, isFromMac = false)
            done(isDone)
        }
    }

    fun ringMac(isOn: Boolean, done: (Boolean) -> Unit) {
        val me = client?.takeIf { it.mac?.canRing == true } ?: return done(false)
        thread(name = "relay-ring") { done(ask(me, JSONObject().put("type", "ringMac").put("on", isOn), seconds = 10)) }
    }

    /** [done] gets false if the Mac refused, didn't answer or isn't there. */
    fun controlMac(action: String, value: Any?, done: (Boolean) -> Unit) {
        val me = client?.takeIf { it.mac?.hasControls == true } ?: return done(false)
        val id = UUID.randomUUID().toString()
        val answer = CompletableFuture<Boolean>()
        me.questions[id] = answer
        answer.orTimeout(10, TimeUnit.SECONDS).whenComplete { isDone, _ -> me.questions.remove(id); done(isDone == true) }
        if (me.isClosed) answer.complete(false)
        // Without a value, this leaves it out.
        send(me, JSONObject().put("type", "macControl").put("id", id).put("action", action).put("value", value))
    }

    /** Null unless the Mac wants to be moved by this phone right now. Never away from home. */
    val touchpad get() = client?.takeIf { !it.isAway && !it.isClosed && it.mac?.touchpad == MacInfo.Touchpad.ON }?.touches

    fun macWatchChanged() { client?.let(::updateWatch) }

    /** The Mac forgets it when the connection ends, so this is also for every new one. */
    private fun updateWatch(me: Client) {
        runCatching {
            sender.execute {
                val isOn = MacControls.isShown
                if (me.mac?.hasControls == true && me.isWatched != isOn) {
                    me.isWatched = isOn
                    tell(me, "macWatch", isOn)
                }
                val hasCard = MacCard.isAllowed(listener)
                if (me.mac?.hasCard == true && me.hasCard != hasCard) {
                    me.hasCard = hasCard
                    tell(me, "macCard", hasCard)
                    if (!hasCard) MacCard.hear(listener, null)
                }
            }
        }
    }

    private fun tell(me: Client, type: String, isOn: Boolean) {
        runCatching { write(me, JSONObject().put("type", type).put("on", isOn).toString()) }
            .onFailure { runCatching { me.socket.close() } }
    }

    /**
     * Returns when the Mac has saved it, or won't. [confirmed] gets the number of bytes the Mac has so far.
     * Calls and messages pass between the pieces.
     */
    fun sendFile(file: OutgoingFile, confirmed: (Long) -> Unit): OutgoingFile.Result {
        val me = client?.takeIf { !it.isAway } ?: return OutgoingFile.Result.REFUSED
        return inTurn(file) { send(me, file, fetch = null, confirmed) }
    }

    /** One that the Mac asked for. */
    private fun deliver(me: Client, file: OutgoingFile, fetch: String, isQuiet: Boolean) {
        val result = inTurn(file) { send(me, file, fetch) {} }
        if (result == OutgoingFile.Result.SENT && !isQuiet) Recent.add(listener, file.name, isFromMac = false)
    }

    private fun inTurn(file: OutgoingFile, send: () -> OutgoingFile.Result): OutgoingFile.Result {
        val turn = CompletableFuture<Boolean>()
        synchronized(line) { line += turn; if (line.size == 1) turn.complete(true) }
        return try {
            file.waitFor(turn)
            if (turn.get()) send() else OutgoingFile.Result.REFUSED
        } catch (_: InterruptedException) {
            OutgoingFile.Result.REFUSED
        } finally {
            file.waitFor(null)
            synchronized(line) { line -= turn; line.firstOrNull()?.complete(true) }
        }
    }

    private fun send(me: Client, file: OutgoingFile, fetch: String?, confirmed: (Long) -> Unit): OutgoingFile.Result {
        if (me.isClosed || file.isCancelled) return OutgoingFile.Result.REFUSED
        val id = UUID.randomUUID().toString()
        fun message(type: String) = JSONObject().put("type", type).put("file", id)
        var isSaved = false
        try {
            // What isn't known is left out.
            val start = message("fileStart").put("name", file.name).put("size", file.size).put("fetch", fetch)
            if (!ask(me, start, file = file)) return OutgoingFile.Result.REFUSED
            val buffer = ByteArray(CHUNK)
            var size = 0L
            while (true) {
                val count = try { file.stream.readNBytes(buffer, 0, CHUNK) } catch (_: Exception) {
                    return OutgoingFile.Result.UNREADABLE
                }
                if (file.isCancelled) return OutgoingFile.Result.REFUSED
                if (count == 0) break
                val data = Base64.encodeToString(buffer, 0, count, Base64.NO_WRAP)
                if (!ask(me, message("fileChunk").put("data", data), file = file)) return OutgoingFile.Result.REFUSED
                size += count
                confirmed(size)
            }
            // The first time, macOS asks whether Relay may use Downloads. Too late to cancel: the Mac has it all.
            isSaved = ask(me, message("fileEnd").put("size", size), seconds = 120)
            return if (isSaved) OutgoingFile.Result.SENT else OutgoingFile.Result.REFUSED
        } finally {
            if (!isSaved) send(me, message("fileCancel"))
        }
    }

    /** Waits for the Mac's answer. False if it refused, didn't answer or disconnected, or if [file] was cancelled. */
    private fun ask(me: Client, message: JSONObject, seconds: Long = 30, file: OutgoingFile? = null): Boolean {
        val id = UUID.randomUUID().toString()
        val answer = CompletableFuture<Boolean>()
        me.questions[id] = answer
        return try {
            if (me.isClosed) return false
            file?.waitFor(answer)
            send(me, message.put("id", id))
            answer.get(seconds, TimeUnit.SECONDS)
        } catch (_: Exception) {
            false
        } finally {
            file?.waitFor(null)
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
        val files = FileRequests(
            me.isAway, reply = { send(me, it) }, confirm = { request, error -> confirm(me, request, error) },
            deliver = { file, fetch, isQuiet -> deliver(me, file, fetch, isQuiet) })
        val watches = Watches(
            listener, me.isAway, reply = { send(me, it) }, confirm = { request, error -> confirm(me, request, error) })
        me.watches = watches
        me.touches = TouchQueue(later = { wait, flush ->
            // It may have stopped in the meantime.
            runCatching {
                sender.schedule(
                    { runCatching(flush).onFailure { runCatching { me.socket.close() } } }, wait, TimeUnit.MILLISECONDS)
            }
        }) { write(me, it.toString()) }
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
                        // It's saved either way.
                        if (message.optBoolean("copy") && file.type.startsWith("image/")) runCatching {
                            copy(ClipData.newUri(listener.contentResolver, "From your Mac", file.uri))
                        }
                        Recent.add(listener, file.name, isFromMac = true, place = file.uri)
                    })
                    "fileCancel" -> if (incoming(message) != null) { incoming?.discard(); incoming = null }
                    "files" -> files.list(message)
                    "thumbnail" -> files.picture(message)
                    "fetchFile" -> files.fetch(message)
                    "fetchCancel" -> files.cancel(message.getString("fetch"))
                    "callLog" -> watches.callLog(message.getBoolean("open"))
                    "phoneWatch" -> watches.phoneWatch(message.getBoolean("on"))
                    "phoneControl" -> watches.phoneControl(message)
                    "copySecret" -> confirm(me, message, attempt {
                        CopyWatch.saveSecret(listener, message.getString("secret"))
                    })
                    "watchCopies" -> watches.watchCopies(message)
                    "dnd" -> watches.setQuiet(message)
                    "watchPictures" -> watches.watchPictures(
                        message.optBoolean("screenshots"), message.optBoolean("photos"))
                    "macCover" -> if (client === me && me.hasCard) {
                        val data = Base64.decode(message.getString("data"), Base64.DEFAULT)
                        MacCard.hearCover(listener, message.getString("title").trim(), data)
                    }
                    "macMedia" -> if (client === me) {
                        val media = MacMedia.from(message)
                        MacControls.hear(media)
                        if (me.hasCard) MacCard.hear(listener, media, me.mac?.name.orEmpty())
                    }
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
                        updateWatch(me)
                        // An older Mac doesn't say.
                        if (message.has("online") && Pairing.setOnline(listener, message.getString("online"))) online.update()
                    }
                    "contacts" -> sender.execute { me.lastContacts = ""; sendContacts(me) }
                    "ping" -> send(me, JSONObject().put("type", "pong"))
                }
            }
        } finally {
            if (client === me) {
                client = null
                MacControls.hear(null)
                MacCard.hear(listener, null)
                if (!stopped) macLeft()
            }
            incoming?.discard()
            sound?.stop()
            me.isClosed = true
            files.close()
            watches.close()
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
    private fun copy(text: String, isSecret: Boolean) = copy(ClipData.newPlainText("From your Mac", text), isSecret)

    private fun copy(clip: ClipData, isSecret: Boolean = false) {
        clip.description.extras = PersistableBundle().apply {
            // Keeps passwords out of the preview Android shows.
            if (isSecret) putBoolean(ClipDescription.EXTRA_IS_SENSITIVE, true)
            // Keeps CopyHelper from sending it back.
            putBoolean(CopyLink.FROM_MAC, true)
        }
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
