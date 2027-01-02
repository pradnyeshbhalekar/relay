package local.relay.companion

import android.content.ComponentName
import android.media.AudioAttributes
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSession
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Handler
import android.util.Base64
import org.json.JSONObject

/** What this phone plays, and its buttons, for the Mac. Uses Relay's notification access. Only used on [handler]'s thread. */
class PhoneMusic(
    private val listener: RelayListener,
    private val handler: Handler,
    private val hasArt: Boolean,
    private val reply: (JSONObject) -> Unit,
) {
    private companion object {
        /** A new song changes its title, state and picture one after the other. */
        const val WAIT = 200L
        const val ART_SIDE = 160
        const val ART_BYTES = 15_000
        val callSounds = setOf(
            AudioAttributes.USAGE_VOICE_COMMUNICATION, AudioAttributes.USAGE_VOICE_COMMUNICATION_SIGNALLING,
            AudioAttributes.USAGE_NOTIFICATION_RINGTONE)
    }

    private val manager = listener.getSystemService(MediaSessionManager::class.java)
    private val access = ComponentName(listener, RelayListener::class.java)
    private var isOn = false
    private var sessions = emptyList<Session>()
    private var last = ""
    private val send = Runnable { runCatching { send() } }
    private val changed = MediaSessionManager.OnActiveSessionsChangedListener { runCatching { use(it.orEmpty()) }; soon() }

    private inner class Session(val controller: MediaController) : MediaController.Callback() {
        val token: MediaSession.Token = controller.sessionToken
        private var state = controller.playbackState
        private var metadata = controller.metadata
        /** Made once for each song. */
        private var art: String? = null
        private var hasMadeArt = false
        /** When it last began to play, as far as Relay has seen. */
        var began = if (state?.isActive == true) 1L else 0L
            private set

        val isPlaying get() = state?.isActive == true
        val isPaused get() = state?.state == PlaybackState.STATE_PAUSED
        val isCall get() = controller.packageName == "com.android.server.telecom" ||
            controller.playbackInfo?.audioAttributes?.usage in callSounds

        override fun onPlaybackStateChanged(new: PlaybackState?) {
            val wasPlaying = isPlaying
            state = new
            if (isPlaying && !wasPlaying) began = System.nanoTime()
            soon()
        }

        override fun onMetadataChanged(new: MediaMetadata?) {
            metadata = new
            art = null
            hasMadeArt = false
            soon()
        }

        override fun onAudioInfoChanged(info: MediaController.PlaybackInfo) = soon()

        fun supports(action: Long) = (state?.actions ?: 0) and action != 0L

        fun message(): JSONObject {
            fun text(vararg names: String) =
                names.firstNotNullOfOrNull { metadata?.getText(it)?.toString()?.trim()?.take(200)?.ifEmpty { null } }
            val message = JSONObject()
                // Some apps don't say what they play.
                .put("title", text(MediaMetadata.METADATA_KEY_TITLE, MediaMetadata.METADATA_KEY_DISPLAY_TITLE) ?: appName())
                .put("artist", text(
                    MediaMetadata.METADATA_KEY_ARTIST, MediaMetadata.METADATA_KEY_ALBUM_ARTIST,
                    MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE) ?: JSONObject.NULL)
                .put("app", controller.packageName)
                .put("playing", isPlaying)
            return if (hasArt) message.put("art", art() ?: JSONObject.NULL) else message
        }

        private fun art(): String? {
            if (!hasMadeArt) {
                hasMadeArt = true
                art = runCatching {
                    listOf(
                        MediaMetadata.METADATA_KEY_ALBUM_ART, MediaMetadata.METADATA_KEY_ART, MediaMetadata.METADATA_KEY_DISPLAY_ICON
                    ).firstNotNullOfOrNull { metadata?.getBitmap(it) }
                        ?.let { Base64.encodeToString(PhoneFiles.small(it, ART_SIDE, ART_BYTES), Base64.NO_WRAP) }
                }.getOrNull()
            }
            return art
        }

        private fun appName() = runCatching {
            listener.packageManager.run { getApplicationLabel(getApplicationInfo(controller.packageName, 0)).toString() }
        }.getOrDefault("Unknown")
    }

    fun watch(isOn: Boolean) {
        if (isOn == this.isOn) return
        this.isOn = isOn
        last = ""
        if (isOn) {
            runCatching { manager.addOnActiveSessionsChangedListener(changed, access, handler) }
            use(active())
            send()
        } else {
            manager.removeOnActiveSessionsChangedListener(changed)
            use(emptyList())
            handler.removeCallbacks(send)
        }
    }

    /** False if there's nothing to control, or it can't do this. */
    fun control(action: String): Boolean {
        // The Mac may also ask without watching.
        val session = chosen(if (isOn) sessions else active().filter { it.packageName != listener.packageName }.map(::Session)) ?: return false
        val buttons = session.controller.transportControls
        when (action) {
            "playPause" -> if (session.isPlaying) buttons.pause() else buttons.play()
            "next" -> if (session.supports(PlaybackState.ACTION_SKIP_TO_NEXT)) buttons.skipToNext() else return false
            "previous" -> if (session.supports(PlaybackState.ACTION_SKIP_TO_PREVIOUS)) buttons.skipToPrevious() else return false
            else -> return false
        }
        return true
    }

    /** Refused while notification access is off. */
    private fun active() = runCatching { manager.getActiveSessions(access) }.getOrDefault(emptyList())

    private fun use(controllers: List<MediaController>) {
        val old = sessions.associateBy { it.token }
        // Relay's own is the Mac's music, in MacCard.
        sessions = controllers.filter { it.packageName != listener.packageName }.map { old[it.sessionToken] ?: Session(it).apply { controller.registerCallback(this, handler) } }
        (old.values - sessions.toSet()).forEach { it.controller.unregisterCallback(it) }
    }

    /** The one that plays, or else the one that did last. Android lists the most recent first. */
    private fun chosen(sessions: List<Session>): Session? {
        val music = sessions.filter { !it.isCall }
        return music.filter { it.isPlaying }.maxByOrNull { it.began } ?: music.filter { it.isPaused }.maxByOrNull { it.began }
    }

    private fun soon() { if (isOn && !handler.hasCallbacks(send)) handler.postDelayed(send, WAIT) }

    private fun send() {
        if (!isOn) return
        val message = chosen(sessions)?.message() ?: JSONObject()
            .put("title", JSONObject.NULL).put("artist", JSONObject.NULL).put("app", JSONObject.NULL).put("playing", false)
            .also { if (hasArt) it.put("art", JSONObject.NULL) }
        message.put("type", "phoneMedia")
        // Most changes are only about how far it is.
        val text = message.toString()
        if (text != last) { last = text; reply(message) }
    }
}
