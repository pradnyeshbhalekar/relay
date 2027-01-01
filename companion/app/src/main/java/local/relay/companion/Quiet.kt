package local.relay.companion

import android.app.NotificationManager
import android.content.Context

/** Do Not Disturb. Only what you let through yourself, such as alarms and some people, still makes a sound. */
object Quiet {
    private fun manager(context: Context) = context.getSystemService(NotificationManager::class.java)

    fun isAllowed(context: Context) = manager(context).isNotificationPolicyAccessGranted

    fun isOn(context: Context) = manager(context).currentInterruptionFilter !in
        setOf(NotificationManager.INTERRUPTION_FILTER_ALL, NotificationManager.INTERRUPTION_FILTER_UNKNOWN)

    fun status(context: Context) = if (!isAllowed(context)) "notAllowed" else if (isOn(context)) "on" else "off"

    /** Android takes a moment. It only ends what Relay began, and not your own modes and schedules. */
    fun set(context: Context, isOn: Boolean) {
        // Otherwise it would stay on after your own schedule ends.
        if (isOn == isOn(context)) return
        manager(context).setInterruptionFilter(
            if (isOn) NotificationManager.INTERRUPTION_FILTER_PRIORITY else NotificationManager.INTERRUPTION_FILTER_ALL)
    }
}
