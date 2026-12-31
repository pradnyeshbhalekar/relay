package local.relay.companion

import android.Manifest
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import android.os.PowerManager
import android.telecom.TelecomManager

val CALL_PERMISSIONS = arrayOf(Manifest.permission.CALL_PHONE, Manifest.permission.READ_CONTACTS)
val TEXT_PERMISSIONS = arrayOf(Manifest.permission.READ_SMS, Manifest.permission.SEND_SMS)
val ALERT_PERMISSIONS = arrayOf(Manifest.permission.POST_NOTIFICATIONS)

/** The setup steps, in order. */
enum class Step(
    val icon: Int,
    val title: String,
    val reason: String,
    val action: String,
    val canSkip: Boolean = false,
) {
    ACCESS(
        R.drawable.ic_notifications, "Turn on notification access",
        "Shows this phone's notifications on your Mac. Turn on Relay in the settings that open, then come back.",
        "Open settings"),
    BACKGROUND(
        R.drawable.ic_battery, "Let Relay run in the background",
        "Otherwise Android pauses it, and calls show up late on your Mac.", "Allow"),
    CALLS(
        R.drawable.ic_call, "Allow calls and contacts",
        "Lets you call from your Mac and see names instead of numbers.", "Allow"),
    TEXTS(
        R.drawable.ic_texts, "Allow texts",
        "Lets you read and send texts on your Mac.", "Allow", canSkip = true),
    ALERTS(
        R.drawable.ic_link, "Allow links and Ring my phone",
        "Lets your Mac send links here and ring this phone when it's lost. Android asks about notifications for this.",
        "Allow", canSkip = true),
    SCAN(
        R.drawable.ic_scan, "Connect your Mac",
        "On your Mac, open Relay and click Pair phone. Then scan the code it shows.", "Scan the code"),
}

/** Everything the screens show about this phone, read again every second while they're open. */
data class PhoneState(
    val hasAccess: Boolean = false,
    val inBackground: Boolean = false,
    val hasCalls: Boolean = false,
    val hasTexts: Boolean = false,
    val hasAlerts: Boolean = false,
    val hasCallControl: Boolean = false,
    val isPaired: Boolean = false,
    val isConnected: Boolean = false,
    val skipped: Set<Step> = emptySet(),
    /** Null while no Mac is connected, or if it has an older version of Relay. */
    val mac: MacInfo? = null,
    val recent: List<Recent.Item> = emptyList(),
) {
    fun isOn(step: Step) = when (step) {
        Step.ACCESS -> hasAccess
        Step.BACKGROUND -> inBackground
        Step.CALLS -> hasCalls
        Step.TEXTS -> hasTexts
        Step.ALERTS -> hasAlerts
        Step.SCAN -> isPaired
    }

    /** The first step that still needs doing. */
    val step get() = Step.entries.firstOrNull { !isOn(it) && it !in skipped } ?: Step.SCAN

    companion object {
        fun read(context: Context): PhoneState {
            fun hasAll(permissions: Array<String>) =
                permissions.all { context.checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }
            return PhoneState(
                hasAccess = context.getSystemService(NotificationManager::class.java)
                    .isNotificationListenerAccessGranted(ComponentName(context, RelayListener::class.java)),
                inBackground = context.getSystemService(PowerManager::class.java)
                    .isIgnoringBatteryOptimizations(context.packageName),
                hasCalls = hasAll(CALL_PERMISSIONS),
                hasTexts = hasAll(TEXT_PERMISSIONS),
                hasAlerts = Alerts.isAllowed(context),
                hasCallControl = context.getSystemService(TelecomManager::class.java).hasManageOngoingCallsPermission(),
                isPaired = Pairing.isPaired(context),
                isConnected = RelayListener.current?.isMacConnected == true,
                mac = RelayListener.current?.mac,
                recent = Recent.list(context),
                skipped = Step.entries.filter { prefs(context).getBoolean(it.name, false) }.toSet(),
            )
        }

        /** Remembered, so that Relay doesn't ask again the next time it's opened. */
        fun skip(context: Context, step: Step) = prefs(context).edit().putBoolean(step.name, true).apply()

        private fun prefs(context: Context) = context.getSharedPreferences("skipped", Context.MODE_PRIVATE)
    }
}
