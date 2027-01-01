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

/** The setup steps, in order. All but the last are also on the permissions page. */
enum class Step(
    val icon: Int,
    val title: String,
    val reason: String,
    val action: String,
    val canSkip: Boolean = false,
    /** Its name and what it's for, on the permissions page. */
    val short: String = "",
    val use: String = "",
    /** What stops working without it, and where Android lets you turn it off. */
    val without: String = "",
) {
    ACCESS(
        R.drawable.ic_notifications, "Turn on notification access",
        "Shows this phone's notifications on your Mac. Turn on Relay in the settings that open, then come back.",
        "Open settings",
        short = "Notification access", use = "Shows your notifications on your Mac",
        without = "Without it, Relay can't connect to your Mac at all."),
    BACKGROUND(
        R.drawable.ic_battery, "Let Relay run in the background",
        "Otherwise Android pauses it, and calls show up late on your Mac.", "Allow",
        short = "Run in the background", use = "Keeps your Mac connected",
        without = "Without it, Android may pause Relay, and calls show up late on your Mac. It's under App battery usage."),
    CALLS(
        R.drawable.ic_call, "Allow calls and contacts",
        "Lets you call from your Mac and see names instead of numbers.", "Allow",
        short = "Calls and contacts", use = "Call from your Mac, and see names",
        without = "Without it, you can't call from your Mac, and you see numbers instead of names. It's under Permissions."),
    TEXTS(
        R.drawable.ic_texts, "Allow texts",
        "Lets you read and send texts on your Mac.", "Allow", canSkip = true,
        short = "Texts", use = "Read and send texts on your Mac",
        without = "Without it, you can't read or send texts on your Mac. It's under Permissions."),
    ALERTS(
        R.drawable.ic_link, "Allow links and Ring my phone",
        "Lets your Mac send links here and ring this phone when it's lost. Android asks about notifications for this.",
        "Allow", canSkip = true,
        short = "Links and Ring my phone", use = "Get links from your Mac, and find this phone",
        without = "Without it, your Mac can't send links here or ring this phone, and you don't see when a file arrives."),
    SCAN(
        R.drawable.ic_scan, "Connect your Mac",
        "On your Mac, open Relay and click Pair phone. Then scan the code it shows.", "Scan the code");

    companion object {
        val permissions = entries - SCAN
    }
}

/** Everything the screens show about this phone, read again every second while they're open. */
data class PhoneState(
    val hasAccess: Boolean = false,
    val inBackground: Boolean = false,
    val hasCalls: Boolean = false,
    val hasTexts: Boolean = false,
    val hasAlerts: Boolean = false,
    val hasCallControl: Boolean = false,
    /** Whether "Send to Mac" is in Quick Settings. */
    val hasTile: Boolean = false,
    val isPaired: Boolean = false,
    val isConnected: Boolean = false,
    /** Connected over the internet instead of Wi-Fi, so files can't be sent. */
    val isAway: Boolean = false,
    val skipped: Set<Step> = emptySet(),
    /** Null while no Mac is connected, or if it has an older version of Relay. */
    val mac: MacInfo? = null,
    val recent: List<Recent.Item> = emptyList(),
    /** Whether the Mac may look through this phone's files. Off until you turn it on, and not part of the setup. */
    val hasFiles: Boolean = false,
    /** Whether the Mac may show the list of calls. Also an extra. */
    val hasCallLog: Boolean = false,
    /** Whether the Mac may turn Do Not Disturb on and off. Another extra. */
    val hasQuiet: Boolean = false,
) {
    fun isOn(step: Step) = when (step) {
        Step.ACCESS -> hasAccess
        Step.BACKGROUND -> inBackground
        Step.CALLS -> hasCalls
        Step.TEXTS -> hasTexts
        Step.ALERTS -> hasAlerts
        Step.SCAN -> isPaired
    }

    /** In a few words, the same ones as on the Mac. */
    val status get() = when {
        !hasAccess -> "Notification access is off"
        !isConnected -> "Looking for your Mac"
        isAway -> "Connected, away"
        else -> "Connected"
    }

    /** How many are off, with the one that the Mac turns on. The extras don't count. */
    val permissionsOff get() = Step.permissions.count { !isOn(it) } + if (hasCallControl) 0 else 1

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
                hasTile = SendTile.isAdded(context),
                isPaired = Pairing.isPaired(context),
                isConnected = RelayListener.current?.isMacConnected == true,
                isAway = RelayListener.current?.isMacAway == true,
                mac = RelayListener.current?.mac,
                recent = Recent.list(context),
                hasFiles = PhoneFiles.isAllowed(),
                hasCallLog = CallHistory.canRead(context),
                hasQuiet = Quiet.isAllowed(context),
                skipped = Step.entries.filter { prefs(context).getBoolean(it.name, false) }.toSet(),
            )
        }

        /** Remembered, so that Relay doesn't ask again the next time it's opened. */
        fun skip(context: Context, step: Step) = prefs(context).edit().putBoolean(step.name, true).apply()

        private fun prefs(context: Context) = context.getSharedPreferences("skipped", Context.MODE_PRIVATE)
    }
}
