package local.relay.companion

import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import okio.ByteString
import okio.ByteString.Companion.toByteString
import java.net.InetAddress
import java.net.Socket
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledFuture
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/**
 * Lets the paired Mac reach this phone over the internet. Both connect to a small server that joins them.
 * What it passes on is the connection the Mac also uses at home, encrypted from end to end, and it ends
 * at [LinkServer] like any other.
 *
 * Everything here avoids waking the phone. The timers only run while it's awake anyway.
 */
class OnlineLink(
    /** Where [LinkServer] listens. */
    private val port: () -> Int?,
    /** Null while it shouldn't be connected. */
    private val target: () -> Target?,
) {
    data class Target(val url: String, val key: String)

    private companion object {
        const val PIECE = 65_536
        const val PING_SECONDS = 240L
        const val FIRST_DELAY = 5L
        const val LONGEST_DELAY = 900L
        /** More than this waiting to be sent, and reading pauses. */
        const val MOST_WAITING = 1_000_000L
    }

    private class Session(val number: Byte, val socket: Socket)

    /** Everything except passing data on happens here, one thing at a time. */
    private val worker = Executors.newSingleThreadScheduledExecutor()
    private val http = OkHttpClient.Builder().readTimeout(0, TimeUnit.SECONDS).build()
    private var current: Target? = null
    private var retry: ScheduledFuture<*>? = null
    private var delay = FIRST_DELAY
    @Volatile private var web: WebSocket? = null
    @Volatile private var session: Session? = null
    @Volatile private var lastHeard = 0L

    init { worker.scheduleWithFixedDelay({ runCatching { check() } }, PING_SECONDS, PING_SECONDS, TimeUnit.SECONDS) }

    private fun work(action: () -> Unit) { runCatching { worker.execute { runCatching(action) } } }

    /** Call this when something that [target] depends on changes. */
    fun update() = work {
        val wanted = target()
        if (wanted == current) return@work
        disconnect()
        current = wanted
        delay = FIRST_DELAY
        if (wanted != null) connect()
    }

    /** The old connection can't work on a new network, and waiting to find out takes long. */
    fun networkChanged() = work {
        if (current == null) return@work
        disconnect()
        delay = FIRST_DELAY
        connect()
    }

    /** Before something is sent: after a long quiet time, makes sure that the server is still there. */
    fun checkSoon() = work { if (System.nanoTime() - lastHeard > TimeUnit.SECONDS.toNanos(60)) check() }

    fun stop() {
        work { current = null; disconnect() }
        worker.shutdown()
        http.dispatcher.executorService.shutdown()
    }

    private fun check() {
        val me = web ?: return
        val asked = System.nanoTime()
        me.send("ping")
        worker.schedule({
            if (web === me && lastHeard < asked) { disconnect(); again() }
        }, 10, TimeUnit.SECONDS)
    }

    private fun connect() {
        val to = current ?: return
        retry?.cancel(false)
        retry = null
        val request = Request.Builder().url(to.url).header("Relay-Key", to.key).header("Relay-Role", "phone").build()
        lastHeard = System.nanoTime()
        web = http.newWebSocket(request, Listener())
    }

    private fun again() {
        retry?.cancel(false)
        retry = worker.schedule({ runCatching { connect() } }, delay, TimeUnit.SECONDS)
        delay = (delay * 2).coerceAtMost(LONGEST_DELAY)
    }

    private fun disconnect() {
        retry?.cancel(false)
        retry = null
        val old = web
        web = null
        end(session)
        old?.close(1000, null)
        old?.cancel()
    }

    private fun end(which: Session?) {
        if (which == null) return
        if (session === which) session = null
        runCatching { which.socket.close() }
    }

    private inner class Listener : WebSocketListener() {
        override fun onOpen(webSocket: WebSocket, response: Response) = heard()

        override fun onMessage(webSocket: WebSocket, text: String) {
            if (web !== webSocket) return
            heard()
            if (text == "pong") return
            // Before anything else, so data that follows goes to the new session.
            end(session)
            val number = text.removePrefix("open:").toIntOrNull()?.takeIf { text.startsWith("open:") } ?: return
            work { delay = FIRST_DELAY }
            val socket = runCatching { Socket(InetAddress.getLoopbackAddress(), port()!!) }.getOrNull()
                ?: return startOver(webSocket, null)
            socket.tcpNoDelay = true
            val new = Session(number.toByte(), socket)
            session = new
            thread(name = "relay-online") { read(webSocket, new) }
        }

        override fun onMessage(webSocket: WebSocket, bytes: ByteString) {
            if (web !== webSocket) return
            heard()
            val to = session ?: return
            if (bytes.size < 2 || bytes[0] != to.number) return
            runCatching { to.socket.getOutputStream().write(bytes.toByteArray(), 1, bytes.size - 1) }
        }

        override fun onClosing(webSocket: WebSocket, code: Int, reason: String) = lost(webSocket)
        override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) = lost(webSocket)

        private fun heard() { lastHeard = System.nanoTime() }

        private fun lost(webSocket: WebSocket) = work {
            if (web !== webSocket) return@work
            disconnect()
            again()
        }
    }

    private fun read(to: WebSocket, from: Session) {
        runCatching {
            val input = from.socket.getInputStream()
            val buffer = ByteArray(PIECE + 1)
            buffer[0] = from.number
            while (true) {
                val count = input.read(buffer, 1, PIECE)
                if (count == -1) break
                while (to.queueSize() > MOST_WAITING && web === to) Thread.sleep(50)
                if (!to.send(buffer.toByteString(0, count + 1))) break
            }
        }
        startOver(to, from)
    }

    /** [LinkServer] ended it, and each session only carries one connection. */
    private fun startOver(on: WebSocket, ended: Session?) {
        runCatching {
            worker.schedule({
                if (web === on && session === ended) on.send("reset")
            }, 5, TimeUnit.SECONDS)
        }
    }
}
