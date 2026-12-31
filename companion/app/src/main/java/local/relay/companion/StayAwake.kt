package local.relay.companion

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.IBinder

/**
 * Android freezes apps it thinks are idle, for up to a minute at a time, even with notification access.
 * The Mac then gets no answer and calls show up late. This tells Android that Relay is in use, which
 * needs a notification. It can be hidden in the phone's settings without stopping this.
 */
class StayAwake : Service() {
    companion object {
        private const val CHANNEL = "link"
        private const val ID = 2

        /** Android only allows this in the background if Relay may run there, so it can fail. */
        fun start(context: Context) {
            runCatching { context.startForegroundService(Intent(context, StayAwake::class.java)) }
        }

        fun stop(context: Context) { context.stopService(Intent(context, StayAwake::class.java)) }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel(CHANNEL, "Link to your Mac", NotificationManager.IMPORTANCE_MIN))
        val open = PendingIntent.getActivity(
            this, 0, Intent(this, MainActivity::class.java), PendingIntent.FLAG_IMMUTABLE)
        val notification = Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.status)
            .setContentTitle("Ready for your Mac")
            .setContentIntent(open)
            .build()
        runCatching { startForeground(ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE) }
            .onFailure { stopSelf() }
        return START_STICKY
    }
}
