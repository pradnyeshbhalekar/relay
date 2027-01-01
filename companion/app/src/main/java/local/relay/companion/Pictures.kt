package local.relay.companion

import android.app.Notification
import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Path
import android.graphics.drawable.Icon
import android.os.Parcelable
import android.service.notification.StatusBarNotification
import android.util.Base64
import java.io.ByteArrayOutputStream
import java.security.MessageDigest

/** The sender's picture in a notification. Kept in memory only, while the notification is there. */
class Pictures(private val context: Context) {
    class Picture(val id: String, val png: String)

    private companion object { const val SIZE = 128 }

    /** By notification, so that each is only drawn once. Null when it has no picture. */
    private val known = mutableMapOf<String, Picture?>()

    fun of(sbn: StatusBarNotification): Picture? {
        val key = name(sbn)
        if (key !in known) known[key] = runCatching { find(sbn.notification) }.getOrNull()
        return known[key]
    }

    fun withId(id: String): Picture? = known.values.firstOrNull { it?.id == id }

    fun keepOnly(active: List<StatusBarNotification>) { known.keys.retainAll(active.map(::name).toSet()) }

    private fun name(sbn: StatusBarNotification) = "${sbn.key} ${sbn.postTime}"

    private fun find(notification: Notification): Picture? {
        val messages = messages(notification)
        val sender = messages.filter { it.senderPerson != null }.maxByOrNull { it.timestamp }?.senderPerson?.icon
        // Some pictures are links that only the app itself can open, so the next one gets a try.
        return listOfNotNull(sender, notification.getLargeIcon()).firstNotNullOfOrNull {
            runCatching { draw(it, isRound = messages.isNotEmpty()) }.getOrNull()
        }
    }

    private fun draw(icon: Icon, isRound: Boolean): Picture? {
        val drawable = icon.loadDrawable(context) ?: return null
        val bitmap = Bitmap.createBitmap(SIZE, SIZE, Bitmap.Config.ARGB_8888)
        val canvas = Canvas(bitmap)
        if (isRound) canvas.clipPath(Path().apply { addCircle(SIZE / 2f, SIZE / 2f, SIZE / 2f, Path.Direction.CW) })
        // Fills the square, and cuts off what doesn't fit.
        val width = drawable.intrinsicWidth.coerceAtLeast(1)
        val height = drawable.intrinsicHeight.coerceAtLeast(1)
        val scale = SIZE / minOf(width, height).toFloat()
        val x = (width * scale / 2).toInt()
        val y = (height * scale / 2).toInt()
        drawable.setBounds(SIZE / 2 - x, SIZE / 2 - y, SIZE / 2 + x, SIZE / 2 + y)
        drawable.draw(canvas)
        val png = ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }.toByteArray()
        val id = MessageDigest.getInstance("SHA-256").digest(png).joinToString("") { "%02x".format(it) }
        return Picture(id, Base64.encodeToString(png, Base64.NO_WRAP))
    }
}

/** The messages in a chat notification, or none if it isn't one. */
fun messages(notification: Notification): List<Notification.MessagingStyle.Message> {
    val bundles = notification.extras.getParcelableArray(Notification.EXTRA_MESSAGES, Parcelable::class.java)
        ?: return emptyList()
    return Notification.MessagingStyle.Message.getMessagesFromBundleArray(bundles)
}
