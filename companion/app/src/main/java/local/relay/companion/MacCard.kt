package local.relay.companion

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Handler
import android.os.Looper

/** What the Mac plays, as a card with buttons in this phone's notifications and on its lock screen. */
object MacCard {
    private const val CHANNEL = "playing"
    private const val ID = 3
    private const val QUIETER = "quieter"
    private const val LOUDER = "louder"
    private const val MAX_COVER = 1200
    /** Something paused for this long is probably forgotten. */
    private const val KEEP_PAUSED = 10 * 60_000L
    /** The Mac looks every second. After this, what it said counts again. */
    private const val TRUST_FOR = 3_000L

    private val main = Handler(Looper.getMainLooper())
    // The rest is only used on the main thread.
    private var session: MediaSession? = null
    private var media: MacMedia? = null
    private var macName = ""
    private var shown: Any? = null
    private val hide = Runnable { hide() }
    private var trustMac: Runnable? = null
    /** The latest one, and the title it belongs to. */
    private var cover: Pair<String, Bitmap>? = null
    private var context: Context? = null

    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)

    /** False if notifications, or only these, are off in Android's settings. */
    fun isAllowed(context: Context) = Alerts.isAllowed(context) &&
        manager(context).getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE

    /** Called from any thread. Null when the Mac is gone. */
    fun hear(context: Context, new: MacMedia?, macName: String = "") {
        val app = context.applicationContext
        main.post {
            trustMac?.let(main::removeCallbacks)
            media = new
            if (new == null) cover = null
            this.context = app
            this.macName = macName
            // The Mac says nothing at all about a title when nothing is open there.
            if (new?.isPlaying == null || (!new.isPlaying && new.title == null)) hide() else show(app, new.isPlaying)
        }
    }

    private fun show(context: Context, isPlaying: Boolean) {
        val media = media ?: return
        val picture = cover?.takeIf { it.first == media.title }?.second
        val now = listOf(media.title, media.artist, isPlaying, macName, picture)
        if (now == shown) return
        // You swiped it away while it was paused, or it was paused long ago.
        if (!isPlaying && manager(context).activeNotifications.none { it.id == ID }) return hide()
        shown = now
        val session = session ?: start(context)
        session.setMetadata(MediaMetadata.Builder()
            .putString(MediaMetadata.METADATA_KEY_TITLE, media.title ?: "Playing on your Mac")
            .putString(MediaMetadata.METADATA_KEY_ARTIST, media.artist ?: macName)
            .putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, picture ?: black)
            .build())
        session.setPlaybackState(PlaybackState.Builder()
            .setActions(
                PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or
                    PlaybackState.ACTION_SKIP_TO_NEXT or PlaybackState.ACTION_SKIP_TO_PREVIOUS)
            .addCustomAction(QUIETER, "Turn your Mac down", R.drawable.ic_quieter)
            .addCustomAction(LOUDER, "Turn your Mac up", R.drawable.ic_volume)
            .setState(
                if (isPlaying) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                PlaybackState.PLAYBACK_POSITION_UNKNOWN, if (isPlaying) 1f else 0f)
            .build())
        session.isActive = true
        manager(context).createNotificationChannel(
            NotificationChannel(CHANNEL, "Playing on your Mac", NotificationManager.IMPORTANCE_LOW))
        val open = PendingIntent.getActivity(
            context, 0, Intent(context, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        runCatching {
            manager(context).notify(ID, Notification.Builder(context, CHANNEL)
                .setSmallIcon(R.drawable.status)
                .setContentTitle(media.title ?: "Playing on your Mac")
                .setContentText(media.artist ?: macName)
                .setSubText(macName)
                .setStyle(Notification.MediaStyle().setMediaSession(session.sessionToken))
                .setVisibility(Notification.VISIBILITY_PUBLIC)
                .setContentIntent(open)
                .setOngoing(isPlaying)
                .build())
        }
        main.removeCallbacks(hide)
        if (!isPlaying) main.postDelayed(hide, KEEP_PAUSED)
    }

    private fun hide() {
        main.removeCallbacks(hide)
        shown = null
        val session = session ?: return
        this.session = null
        session.release()
        context?.let { manager(it).cancel(ID) }
    }

    private fun start(context: Context) = MediaSession(context, "Relay").also {
        session = it
        it.setCallback(object : MediaSession.Callback() {
            override fun onPlay() = choose(context, isPlaying = true)
            override fun onPause() = choose(context, isPlaying = false)
            override fun onSkipToNext() = MacControls.next()
            override fun onSkipToPrevious() = MacControls.previous()
            override fun onCustomAction(action: String, extras: android.os.Bundle?) = MacControls.step(isUp = action == LOUDER)
        }, main)
    }

    private fun choose(context: Context, isPlaying: Boolean) {
        // The Mac only has one button for both.
        if (media?.isPlaying != isPlaying) MacControls.playPause()
        show(context, isPlaying)
        trustMac?.let(main::removeCallbacks)
        trustMac = Runnable { media?.isPlaying?.let { show(context, it) } }.also { main.postDelayed(it, TRUST_FOR) }
    }

    /** Called from any thread. Comes after the song itself, and only when the song changes. */
    fun hearCover(context: Context, title: String, data: ByteArray) {
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(data, 0, data.size, size)
        if (size.outWidth !in 1..MAX_COVER || size.outHeight !in 1..MAX_COVER) return
        val picture = BitmapFactory.decodeByteArray(data, 0, data.size) ?: return
        val app = context.applicationContext
        main.post {
            cover = title to picture
            // Only if the card is there. Otherwise it comes with the card.
            if (session != null) media?.isPlaying?.let { show(app, it) }
        }
    }

    /** Android fills the card with this. Without one, it would choose a color by itself. */
    private val black by lazy { Bitmap.createBitmap(8, 8, Bitmap.Config.ARGB_8888).apply { eraseColor(Color.BLACK) } }
}
