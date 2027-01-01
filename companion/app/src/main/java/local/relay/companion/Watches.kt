package local.relay.companion

import android.app.AppOpsManager
import android.database.ContentObserver
import android.os.Handler
import android.os.HandlerThread
import android.os.Process
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/**
 * What one connected Mac wants to hear about: the list of calls, the music, new pictures, and what's copied. Nothing is watched until
 * the Mac asks, and everything stops when it leaves. All of it happens on one thread, which only exists if it's needed.
 */
class Watches(
    private val listener: RelayListener,
    private val isAway: Boolean,
    private val reply: (JSONObject) -> Unit,
    private val confirm: (request: JSONObject, error: String?) -> Unit,
) {
    private companion object { const val CALL_LOG_WAIT = 1_000L; const val QUIET_WAIT = 200L; const val QUIET_TRIES = 6 }

    private var isClosed = false
    private var thread: HandlerThread? = null
    private val handler by lazy {
        Handler(HandlerThread("relay-watch", Process.THREAD_PRIORITY_BACKGROUND).also { thread = it; it.start() }.looper)
    }
    private val music by lazy { PhoneMusic(listener, handler, hasArt = !isAway, reply) }
    private val pictures by lazy { NewPictures(listener, handler, reply) }

    /** Something going wrong in here mustn't stop the rest of Relay. */
    @Synchronized private fun later(action: () -> Unit) {
        if (!isClosed) handler.post { runCatching(action) }
    }

    fun phoneWatch(isOn: Boolean) = later { music.watch(isOn) }

    fun phoneControl(request: JSONObject) = later {
        val isDone = runCatching { music.control(request.optString("action")) }.getOrDefault(false)
        confirm(request, if (isDone) null else "commandFailed")
    }

    fun watchPictures(screenshots: Boolean, photos: Boolean) {
        // They're only for when the Mac is near.
        if (!isAway) later { pictures.watch(screenshots, photos) }
    }

    /** A permission may have been turned on or off. */
    @Synchronized fun accessChanged() {
        // Nothing to do for a Mac that never asked for any of this.
        if (thread != null) later { if (isCallLogOpen) sendCallLog(); if (!isAway) pictures.update() }
    }

    @Synchronized fun close() {
        if (thread != null) later { stopCopies(); watchCallLog(false); music.watch(false); pictures.watch(screenshots = false, photos = false) }
        isClosed = true
        thread?.quitSafely()
    }

    /** Android needs a moment for it, so the answer waits for what really happened. */
    fun setQuiet(request: JSONObject) = later {
        val isOn = request.optBoolean("on")
        val error = runCatching {
            if (Quiet.isAllowed(listener)) { Quiet.set(listener, isOn); null } else "dndNotAllowed"
        }.getOrDefault("commandFailed")
        if (error != null) confirm(request, error) else answerQuiet(request, isOn, tries = QUIET_TRIES)
    }

    private fun answerQuiet(request: JSONObject, isOn: Boolean, tries: Int) {
        when {
            Quiet.isOn(listener) == isOn -> confirm(request, null)
            tries > 0 -> handler.postDelayed({ runCatching { answerQuiet(request, isOn, tries - 1) } }, QUIET_WAIT)
            else -> confirm(request, if (isOn) "commandFailed" else "dndStillOn")
        }
    }

    // What's copied on this phone. Only used on the handler's thread.

    private var copies: CopyWatch? = null

    fun watchCopies(request: JSONObject) = later {
        if (!request.optBoolean("on")) {
            stopCopies()
            return@later confirm(request, null)
        }
        if (copies?.isRunning != true) {
            copies = CopyWatch.start(listener, onCopy = {
                reply(JSONObject().put("type", "clipboard").put("id", UUID.randomUUID().toString()).put("text", it)
                    .put("auto", true))
            }, onEnd = { ended ->
                later { if (copies === ended) { copies = null; reply(JSONObject().put("type", "copiesEnded")) } }
            })
        }
        confirm(request, if (copies == null) "copyHelperMissing" else null)
    }

    private fun stopCopies() {
        val old = copies
        copies = null
        old?.stop()
    }

    // The list of calls. Only used on the handler's thread.

    private var isCallLogOpen = false
    private var isObserving = false
    private var lastCallLog = ""
    private val resend = Runnable { runCatching { sendCallLog() } }

    private val observer by lazy {
        object : ContentObserver(handler) {
            override fun onChange(selfChange: Boolean) {
                // One call changes it several times.
                if (!handler.hasCallbacks(resend)) handler.postDelayed(resend, CALL_LOG_WAIT)
            }
        }
    }
    /** It can also be allowed in Android's settings, without opening Relay. */
    private val permissionListener = AppOpsManager.OnOpChangedListener { _, _ -> accessChanged() }

    fun callLog(isOpen: Boolean) = later { watchCallLog(isOpen) }

    private fun watchCallLog(isOpen: Boolean) {
        val ops = listener.getSystemService(AppOpsManager::class.java)
        if (isOpen != isCallLogOpen) {
            isCallLogOpen = isOpen
            runCatching {
                if (isOpen) ops.startWatchingMode(AppOpsManager.OPSTR_READ_CALL_LOG, listener.packageName, permissionListener)
                else ops.stopWatchingMode(permissionListener)
            }
        }
        lastCallLog = ""
        if (isOpen) return sendCallLog()
        handler.removeCallbacks(resend)
        if (isObserving) listener.contentResolver.unregisterContentObserver(observer)
        isObserving = false
    }

    private fun sendCallLog() {
        if (!isCallLogOpen) return
        if (!isObserving && CallHistory.canRead(listener)) {
            listener.contentResolver.registerContentObserver(CallHistory.CHANGES, true, observer)
            isObserving = true
        }
        val message = runCatching { CallHistory.latest(listener) }
            .getOrElse { JSONObject().put("type", "callLog").put("allowed", true).put("entries", JSONArray()).put("failed", true) }
        val text = message.toString()
        if (text != lastCallLog) { lastCallLog = text; reply(message) }
    }
}
