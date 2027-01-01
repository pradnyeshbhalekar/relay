package local.relay.companion

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri

/** Notifications Relay shows on the phone: links and files from the Mac, and the "find my phone" sound. */
object Alerts {
    private const val LINKS = "links"
    private const val FILES = "files"
    private const val RING = "ring"
    private const val RING_ID = 1
    private const val RING_FOR = 60_000L

    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)

    fun isAllowed(context: Context) =
        context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED &&
            manager(context).areNotificationsEnabled()

    /** Null if it isn't an ordinary web link. */
    fun webLink(text: String): Uri? = runCatching { Uri.parse(text) }.getOrNull()?.takeIf {
        text.length <= 2000 && it.scheme?.lowercase() in setOf("http", "https") && !it.host.isNullOrBlank()
    }

    /** Android doesn't let background apps open pages, so this waits for a tap. */
    fun showLink(context: Context, text: String): String? {
        val link = webLink(text) ?: return "notAWebLink"
        if (!isAllowed(context)) return "alertsNotAllowed"
        manager(context).createNotificationChannel(
            NotificationChannel(LINKS, "Links from your Mac", NotificationManager.IMPORTANCE_HIGH))
        val open = PendingIntent.getActivity(
            context, text.hashCode(), Intent(Intent.ACTION_VIEW, link).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        manager(context).notify("link", text.hashCode(), Notification.Builder(context, LINKS)
            .setSmallIcon(R.drawable.status)
            .setContentTitle("Link from your Mac")
            .setContentText(text)
            .setContentIntent(open)
            .setAutoCancel(true)
            .build())
        return null
    }

    /** Only a notice: the file is in Downloads whether or not Relay may show this. */
    fun showFile(context: Context, file: Uri, name: String, type: String) {
        if (!isAllowed(context)) return
        manager(context).createNotificationChannel(
            NotificationChannel(FILES, "Files from your Mac", NotificationManager.IMPORTANCE_DEFAULT))
        val view = Intent(Intent.ACTION_VIEW).setDataAndType(file, type)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        val open = PendingIntent.getActivity(
            context, file.hashCode(), view, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        manager(context).notify("file", file.hashCode(), Notification.Builder(context, FILES)
            .setSmallIcon(R.drawable.status)
            .setContentTitle("File from your Mac")
            .setContentText(name)
            .setContentIntent(open)
            .setAutoCancel(true)
            .build())
    }

    /**
     * Android plays the sound itself, at alarm volume, so it works on silent and with Relay in the
     * background. It repeats until dismissed, or for a minute.
     */
    fun ring(context: Context): String? {
        if (!isAllowed(context)) return "alertsNotAllowed"
        val sound = RingtoneManager.getActualDefaultRingtoneUri(context, RingtoneManager.TYPE_ALARM)
            ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE)
        manager(context).createNotificationChannel(
            NotificationChannel(RING, "Ring my phone", NotificationManager.IMPORTANCE_HIGH).apply {
                setSound(sound, AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ALARM)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build())
                enableVibration(true)
                // Still heard in Do Not Disturb, even if alarms aren't. Android ignores this without access to it.
                setBypassDnd(true)
            })
        val stop = PendingIntent.getBroadcast(
            context, 0, Intent(context, StopRingingReceiver::class.java), PendingIntent.FLAG_IMMUTABLE)
        val notification = Notification.Builder(context, RING)
            .setSmallIcon(R.drawable.status)
            .setContentTitle("Your Mac is looking for this phone")
            .setContentText("Tap to stop the sound")
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setContentIntent(stop)
            .setDeleteIntent(stop)
            .setTimeoutAfter(RING_FOR)
            .build()
        notification.flags = notification.flags or Notification.FLAG_INSISTENT
        manager(context).notify(RING, RING_ID, notification)
        return null
    }

    fun stopRinging(context: Context) = manager(context).cancel(RING, RING_ID)

    fun isRinging(context: Context) = manager(context).activeNotifications.any { it.tag == RING }
}

/** Runs when you tap the "looking for this phone" notification. */
class StopRingingReceiver : android.content.BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) = Alerts.stopRinging(context)
}
