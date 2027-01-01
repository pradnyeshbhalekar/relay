package local.relay.companion

import android.Manifest
import android.annotation.SuppressLint
import android.app.AppOpsManager
import android.app.KeyguardManager
import android.app.Notification
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.RemoteInput
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.database.ContentObserver
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.ConnectivityManager
import android.net.LinkProperties
import android.net.Network
import android.net.Uri
import android.os.BatteryManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.provider.ContactsContract
import android.provider.ContactsContract.CommonDataKinds.Phone
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import android.telecom.TelecomManager
import android.util.Base64
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream

/** Android keeps this running while notification access is on. Nothing here is saved or logged. */
class RelayListener : NotificationListenerService() {
    companion object {
        @Volatile var current: RelayListener? = null
            private set
    }

    @Volatile private var server: LinkServer? = null
    val pictures = Pictures(this)
    private var isWatchingContacts = false
    private var isWatchingTexts = false
    private var isWatchingBattery = false
    private var isWatchingNetwork = false
    private var isWatchingFiles = false
    @Volatile private var battery = -1
    @Volatile private var isCharging = false

    private val batteryReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val scale = intent.getIntExtra(BatteryManager.EXTRA_SCALE, 100).coerceAtLeast(1)
            battery = intent.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) * 100 / scale
            isCharging = intent.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) != 0
            server?.statusChanged()
            server?.updateOnline()
        }
    }

    private val saverReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) { server?.updateOnline() }
    }

    private val quietReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) { server?.statusChanged() }
    }

    /** False in Battery Saver, or when the battery is low. */
    val hasPowerForOnline get() = isCharging ||
        (battery !in 0..<20 && !getSystemService(PowerManager::class.java).isPowerSaveMode)

    private val networkCallback = object : ConnectivityManager.NetworkCallback() {
        override fun onAvailable(network: Network) { server?.networkChanged() }
        override fun onLinkPropertiesChanged(network: Network, properties: LinkProperties) { server?.networkLost() }
        override fun onLost(network: Network) { server?.networkLost() }
    }

    private val contactsObserver = object : ContentObserver(Handler(Looper.getMainLooper())) {
        override fun onChange(selfChange: Boolean) { server?.contactsChanged() }
    }

    private val textsObserver = object : ContentObserver(Handler(Looper.getMainLooper())) {
        override fun onChange(selfChange: Boolean) { server?.textsChanged() }
    }

    /** Phone files were turned on or off in Android's settings. */
    private val filesListener = AppOpsManager.OnOpChangedListener { _, _ -> server?.accessChanged() }

    override fun onListenerConnected() {
        current = this
        startWatching()
        restartServer()
    }

    override fun onListenerDisconnected() = shutDown()

    override fun onDestroy() {
        shutDown()
        super.onDestroy()
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) = changed(sbn)
    override fun onNotificationRemoved(sbn: StatusBarNotification) = changed(sbn)

    /** Do Not Disturb was turned on or off, here or on the phone. */
    override fun onInterruptionFilterChanged(filter: Int) { server?.statusChanged() }

    private fun changed(sbn: StatusBarNotification) {
        // Relay's own only matter for showing whether the phone is ringing.
        if (sbn.packageName == packageName) server?.statusChanged() else server?.notificationsChanged()
    }

    val isMacConnected get() = server?.isMacConnected == true
    val isMacAway get() = server?.isMacAway == true
    /** Null while no Mac is connected, or if it has an older version of Relay. */
    val mac get() = server?.mac

    @Synchronized
    fun restartServer() {
        server?.stop()
        val isPaired = Pairing.isPaired(this)
        server = if (isPaired) LinkServer(this).also { it.start() } else null
        if (isPaired) StayAwake.start(this) else StayAwake.stop(this)
    }

    @Synchronized
    private fun shutDown() {
        server?.stop()
        server = null
        StayAwake.stop(this)
        if (isWatchingContacts) contentResolver.unregisterContentObserver(contactsObserver)
        isWatchingContacts = false
        if (isWatchingTexts) contentResolver.unregisterContentObserver(textsObserver)
        isWatchingTexts = false
        if (isWatchingBattery) { unregisterReceiver(batteryReceiver); unregisterReceiver(saverReceiver); unregisterReceiver(quietReceiver) }
        isWatchingBattery = false
        if (isWatchingNetwork) getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(networkCallback)
        isWatchingNetwork = false
        if (isWatchingFiles) getSystemService(AppOpsManager::class.java).stopWatchingMode(filesListener)
        isWatchingFiles = false
        if (current === this) current = null
    }

    /**
     * Lists every app with a notification, but only includes text from the chosen ones.
     * Null while Android restarts Relay's access, which isn't the same as having no notifications.
     */
    fun snapshot(chosen: Set<String>): JSONObject? {
        val active = (activeNotifications ?: return null).filter { it.packageName != packageName }
        pictures.keepOnly(active)
        val ranking = Ranking()
        val rankings = currentRanking
        val items = JSONArray()
        for (sbn in active) {
            if (sbn.packageName !in chosen) continue
            val notification = sbn.notification
            val extras = notification.extras
            val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty().trim()
            val text = extras.getCharSequence(Notification.EXTRA_TEXT)?.toString().orEmpty().trim()
            val longText = extras.getCharSequence(Notification.EXTRA_BIG_TEXT)?.toString().orEmpty().trim().take(4000)
            val skipped = Notification.FLAG_ONGOING_EVENT or Notification.FLAG_GROUP_SUMMARY or
                Notification.FLAG_FOREGROUND_SERVICE
            val alerts = rankings.getRanking(sbn.key, ranking) &&
                ranking.importance >= NotificationManager.IMPORTANCE_DEFAULT &&
                ranking.matchesInterruptionFilter()
            items.put(JSONObject()
                .put("app", sbn.packageName)
                .put("key", sbn.key)
                .put("conversation", notification.shortcutId.orEmpty())
                .put("title", title)
                .put("text", text)
                .put("when", notification.`when`.toString())
                .put("canReply", replyAction(notification) != null)
                .put("show", alerts && notification.flags and skipped == 0 && !isOwnMessage(notification))
                .put("longText", if (longText == text) "" else longText)
                .put("hidden", text.isNotEmpty() && text == hiddenText)
                .put("picture", pictures.of(sbn)?.id ?: JSONObject.NULL))
        }
        return JSONObject()
            .put("type", "snapshot")
            .put("certain", true)
            .put("apps", JSONArray(active.map { it.packageName }.distinct().sorted()))
            .put("items", items)
    }

    /** After a reply, apps repost the chat with your own message last. That isn't news. */
    private fun isOwnMessage(notification: Notification): Boolean {
        val last = messages(notification).maxByOrNull { it.timestamp } ?: return false
        return last.senderPerson == null
    }

    /** What Android puts in place of a text with a login code. Null if this version has no such text. */
    private val hiddenText: String? by lazy {
        val system = android.content.res.Resources.getSystem()
        @SuppressLint("DiscouragedApi")
        val id = system.getIdentifier("redacted_notification_message", "string", "android")
        id.takeIf { it != 0 }?.let { runCatching { system.getString(it) }.getOrNull() }
    }

    private fun replyAction(notification: Notification): Notification.Action? =
        notification.actions?.firstOrNull { action ->
            action.remoteInputs?.any { it.allowFreeFormInput } == true
        }

    /** Returns null if the reply was handed to the app, or the reason it wasn't. */
    fun reply(key: String, conversation: String, text: String): String? {
        val sbn = activeNotifications.orEmpty().firstOrNull { it.key == key }
            ?: return "That notification is no longer on the phone."
        // Never risk sending to a different chat that reuses the same notification.
        if (sbn.notification.shortcutId.orEmpty() != conversation) return "That notification has changed."
        val action = replyAction(sbn.notification) ?: return "This app doesn't allow a reply here."
        if (action.isAuthenticationRequired && getSystemService(KeyguardManager::class.java).isDeviceLocked) {
            return "Unlock the phone to reply here."
        }
        val inputs = action.remoteInputs
        val results = Bundle()
        inputs.filter { it.allowFreeFormInput }.forEach { results.putCharSequence(it.resultKey, text) }
        val intent = Intent().addFlags(Intent.FLAG_RECEIVER_FOREGROUND)
        RemoteInput.addResultsToIntent(inputs, intent, results)
        RemoteInput.setResultsSource(intent, RemoteInput.SOURCE_FREE_FORM_INPUT)
        return try {
            action.actionIntent.send(this, 0, intent)
            null
        } catch (_: PendingIntent.CanceledException) {
            "The app no longer accepts a reply here."
        }
    }

    // Calls and contacts

    fun callsChanged() { server?.callsChanged() }

    fun status(): JSONObject = JSONObject()
        .put("type", "status")
        .put("model", Build.MODEL)
        .put("battery", battery)
        .put("charging", isCharging)
        .put("shares", true)
        .put("home", Addresses.home() ?: JSONObject.NULL)
        .put("metered", getSystemService(ConnectivityManager::class.java).isActiveNetworkMetered)
        .put("ringing", Alerts.isRinging(this))
        .put("files", PhoneFiles.isAllowed())
        .put("dnd", Quiet.status(this))

    /** Returns false if the Mac isn't connected. */
    fun openOnMac(link: String) = server?.openOnMac(link) == true

    fun copyOnMac(text: String, done: (Boolean) -> Unit) = server?.copyOnMac(text, done) ?: done(false)

    /** Takes as long as the file does, so not on the main thread. */
    fun sendFile(file: OutgoingFile, confirmed: (Long) -> Unit) =
        server?.sendFile(file, confirmed) ?: OutgoingFile.Result.REFUSED

    fun ringMac(isOn: Boolean, done: (Boolean) -> Unit) = server?.ringMac(isOn, done) ?: done(false)

    /** Null while this phone can't be the Mac's touchpad. */
    val touchpad get() = server?.touchpad

    fun controlMac(action: String, value: Any?, done: (Boolean) -> Unit) =
        server?.controlMac(action, value, done) ?: done(false)

    fun macWatchChanged() { server?.macWatchChanged() }

    fun callMissed(number: String) { server?.callMissed(number) }

    /** A permission may have been turned on or off in Android's settings. */
    fun accessChanged() { server?.accessChanged() }

    /** Called after calls, contacts or texts were allowed on the setup screen. */
    fun permissionsChanged() {
        startWatching()
        server?.callsChanged()
        server?.contactsChanged()
        server?.textsChanged()
        server?.accessChanged()
    }

    @Synchronized
    private fun startWatching() {
        if (!isWatchingBattery) {
            isWatchingBattery = true
            registerReceiver(batteryReceiver, IntentFilter(Intent.ACTION_BATTERY_CHANGED))
            registerReceiver(saverReceiver, IntentFilter(PowerManager.ACTION_POWER_SAVE_MODE_CHANGED))
            registerReceiver(quietReceiver, IntentFilter(NotificationManager.ACTION_NOTIFICATION_POLICY_ACCESS_GRANTED_CHANGED))
        }
        if (!isWatchingNetwork) {
            isWatchingNetwork = true
            getSystemService(ConnectivityManager::class.java).registerDefaultNetworkCallback(networkCallback)
        }
        if (!isWatchingFiles) {
            // Android has no public name for this one.
            isWatchingFiles = runCatching {
                getSystemService(AppOpsManager::class.java)
                    .startWatchingMode("android:manage_external_storage", packageName, filesListener)
            }.isSuccess
        }
        if (!isWatchingContacts && isAllowed(Manifest.permission.READ_CONTACTS)) {
            contentResolver.registerContentObserver(ContactsContract.Contacts.CONTENT_URI, true, contactsObserver)
            isWatchingContacts = true
        }
        if (!isWatchingTexts && Texts.canRead(this)) {
            contentResolver.registerContentObserver(Texts.CHANGES, true, textsObserver)
            isWatchingTexts = true
        }
    }

    private fun isAllowed(permission: String) = checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    fun calls(): JSONObject = JSONObject()
        .put("type", "calls")
        .put("allowed", getSystemService(TelecomManager::class.java).hasManageOngoingCallsPermission())
        .put("calls", CallService.list())
        .put("audio", CallService.audio() ?: JSONObject.NULL)

    fun contacts(): JSONObject {
        val people = JSONArray()
        val message = JSONObject().put("type", "contacts").put("people", people)
        if (!isAllowed(Manifest.permission.READ_CONTACTS)) return message.put("allowed", false)
        val columns = arrayOf(Phone.DISPLAY_NAME_PRIMARY, Phone.NUMBER, Phone.STARRED)
        contentResolver.query(Phone.CONTENT_URI, columns, null, null, null)?.use { rows ->
            while (rows.moveToNext()) {
                val number = rows.getString(1) ?: continue
                people.put(JSONObject().put("name", rows.getString(0) ?: number)
                    .put("number", number).put("favorite", rows.getInt(2) == 1))
            }
        }
        return message.put("allowed", true)
    }

    /** Returns null if Android accepted the call, or the name of the error to show on the Mac. */
    @SuppressLint("MissingPermission")
    fun dial(number: String): String? {
        if (!Regex("\\+?[0-9]{3,20}").matches(number)) return "invalidNumber"
        if (!isAllowed(Manifest.permission.CALL_PHONE)) return "callsNotAllowed"
        if (CallService.list().length() > 0) return "alreadyOnCall"
        getSystemService(TelecomManager::class.java).placeCall(Uri.fromParts("tel", number, null), Bundle())
        return null
    }

    fun appInfo(app: String): JSONObject? = try {
        val info = packageManager.getApplicationInfo(app, 0)
        val bitmap = Bitmap.createBitmap(128, 128, Bitmap.Config.ARGB_8888)
        packageManager.getApplicationIcon(info).apply {
            setBounds(0, 0, 128, 128)
            draw(Canvas(bitmap))
        }
        val png = ByteArrayOutputStream().also { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
        JSONObject().put("type", "app").put("app", app)
            .put("name", packageManager.getApplicationLabel(info).toString())
            .put("icon", Base64.encodeToString(png.toByteArray(), Base64.NO_WRAP))
    } catch (_: Exception) {
        null
    }
}
