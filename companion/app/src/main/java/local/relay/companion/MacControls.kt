package local.relay.companion

import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import org.json.JSONObject

/** What plays on the Mac and how loud. Null for what the Mac doesn't know or can't change. */
data class MacMedia(
    val volume: Int? = null,
    val isMuted: Boolean = false,
    val title: String? = null,
    val artist: String? = null,
    val isPlaying: Boolean? = null,
) {
    companion object {
        fun from(message: JSONObject): MacMedia {
            fun text(name: String) =
                if (message.isNull(name)) null else message.getString(name).trim().take(200).ifEmpty { null }
            return MacMedia(
                volume = message.optInt("volume", -1).takeIf { it in 0..100 },
                isMuted = message.optBoolean("muted"),
                title = text("title"),
                artist = text("artist"),
                isPlaying = if (message.isNull("playing")) null else message.optBoolean("playing"))
        }
    }
}

/** Controls the Mac from this phone. The Mac only says what it plays while the controls are on the screen. */
object MacControls {
    /** The Mac looks every 2 seconds, and until then it may still say what it was before. */
    private const val TRUST_FOR = 3_000L
    private const val VOLUME_EVERY = 100L

    private val main = Handler(Looper.getMainLooper())

    /** Null until the Mac has said it. */
    var media by mutableStateOf<MacMedia?>(null)
        private set
    /** Why the last thing didn't work, or null if it did. */
    var problem by mutableStateOf<String?>(null)
        private set
    /** Whether the controls are on the screen. */
    @Volatile var isShown = false
        private set

    private var heard: MacMedia? = null
    /** What was just chosen here, in place of what the Mac said before that. */
    private var volume: Int? = null
    private var isMuted: Boolean? = null
    private var isPlaying: Boolean? = null
    private var nextVolume: Int? = null
    private var volumeSent = 0L

    private val sendVolume = Runnable {
        val value = nextVolume ?: return@Runnable
        nextVolume = null
        volumeSent = SystemClock.uptimeMillis()
        send("volume", value, "Your Mac's volume can't be changed right now.")
    }
    private val trustMac = Runnable { forget() }

    fun show(isShown: Boolean) {
        this.isShown = isShown
        if (!isShown) { problem = null; clear() }
        RelayListener.current?.macWatchChanged()
    }

    /** Called from any thread. Null when the Mac is gone. */
    fun hear(new: MacMedia?) {
        main.post {
            if (new == null) clear() else if (isShown) { heard = new; update() }
        }
    }

    fun playPause() {
        media?.isPlaying?.let { isPlaying = !it; trustLater() }
        send("playPause", null, "Your Mac couldn't do that.")
    }

    fun next() = send("next", null, "Your Mac couldn't do that.")
    fun previous() = send("previous", null, "Your Mac couldn't do that.")
    /** A little louder or quieter, for a button. The Mac knows how loud it is. */
    fun step(isUp: Boolean) = send(if (isUp) "louder" else "quieter", null, "Your Mac's volume can't be changed right now.")
    fun lock() = send("lock", null, "Your Mac didn't confirm that it's locked.")

    fun mute(isOn: Boolean) {
        isMuted = isOn
        trustLater()
        send("mute", isOn, "Your Mac's sound can't be muted right now.")
    }

    /** Can be called for every step of the slider. The Mac gets some of them, and always the last. */
    fun setVolume(value: Int) {
        volume = value
        // The Mac does the same.
        if (value > 0) isMuted = false
        trustLater()
        val isWaiting = nextVolume != null
        nextVolume = value
        if (isWaiting) return
        val wait = volumeSent + VOLUME_EVERY - SystemClock.uptimeMillis()
        if (wait <= 0) sendVolume.run() else main.postDelayed(sendVolume, wait)
    }

    private fun send(action: String, value: Any?, whenRefused: String) {
        val done = { isDone: Boolean ->
            main.post {
                problem = if (isDone || !isShown) null else whenRefused
                if (!isDone) forget()
            }
            Unit
        }
        RelayListener.current?.controlMac(action, value, done) ?: done(false)
    }

    private fun trustLater() {
        main.removeCallbacks(trustMac)
        main.postDelayed(trustMac, TRUST_FOR)
        update()
    }

    private fun forget() {
        volume = null
        isMuted = null
        isPlaying = null
        update()
    }

    private fun clear() {
        heard = null
        forget()
    }

    private fun update() {
        media = heard?.let {
            it.copy(
                volume = if (it.volume == null) null else volume ?: it.volume,
                isMuted = isMuted ?: it.isMuted,
                isPlaying = isPlaying ?: it.isPlaying)
        }
    }
}
