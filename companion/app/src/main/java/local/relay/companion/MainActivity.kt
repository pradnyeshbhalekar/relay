package local.relay.companion

import android.Manifest
import android.app.Activity
import android.app.AlertDialog
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import android.telecom.TelecomManager
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.codescanner.GmsBarcodeScannerOptions
import com.google.mlkit.vision.codescanner.GmsBarcodeScanning
import kotlin.concurrent.thread

/** The setup screen. Relay does its work in RelayListener, so this can stay closed. */
class MainActivity : Activity() {
    private lateinit var status: TextView
    private lateinit var access: Button
    private lateinit var scan: Button
    private lateinit var battery: Button
    private var isPairing = false
    private lateinit var calls: Button
    private lateinit var texts: Button
    private lateinit var alerts: Button
    private lateinit var unpair: Button

    private val callPermissions = arrayOf(Manifest.permission.CALL_PHONE, Manifest.permission.READ_CONTACTS)
    private val textPermissions = arrayOf(Manifest.permission.READ_SMS, Manifest.permission.SEND_SMS)

    private val refresh = object : Runnable {
        override fun run() {
            update()
            status.postDelayed(this, 1000)
        }
    }

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val padding = (24 * resources.displayMetrics.density).toInt()
        status = TextView(this).apply { textSize = 18f; setPadding(0, 0, 0, padding) }
        access = button {
            startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS).putExtra(
                Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME, component().flattenToString()))
        }
        scan = button { scan() }
        battery = button {
            startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName")))
        }
        calls = button { requestPermissions(callPermissions, 1) }
        texts = button { requestPermissions(textPermissions, 2) }
        alerts = button { requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 3) }
        unpair = button {
            AlertDialog.Builder(this)
                .setMessage("Your Mac will disconnect. To connect again, scan a new code on it.")
                .setNegativeButton("Keep paired", null)
                .setPositiveButton("Unpair") { _, _ ->
                    Pairing.unpair(this)
                    RelayListener.current?.restartServer()
                    update()
                }
                .show()
        }
        // Scrolls, so that large text can't push the last buttons off the screen.
        setContentView(ScrollView(this).apply {
            setOnApplyWindowInsetsListener { view, insets ->
                val bars = insets.getInsets(android.view.WindowInsets.Type.systemBars())
                view.setPadding(padding, bars.top + padding, padding, bars.bottom + padding)
                insets
            }
            addView(LinearLayout(context).apply {
                orientation = LinearLayout.VERTICAL
                listOf<android.view.View>(status, access, scan, battery, calls, texts, alerts, unpair)
                    .forEach { addView(it) }
            })
        })
    }

    override fun onResume() { super.onResume(); refresh.run() }
    override fun onPause() { status.removeCallbacks(refresh); super.onPause() }

    override fun onRequestPermissionsResult(request: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(request, permissions, results)
        RelayListener.current?.permissionsChanged()
        // After two refusals Android stops asking, so go to the app's settings instead.
        val isBlocked = permissions.indices.any {
            results[it] != PackageManager.PERMISSION_GRANTED && !shouldShowRequestPermissionRationale(permissions[it])
        }
        if (isBlocked) {
            startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
        }
    }

    private fun scan() {
        val options = GmsBarcodeScannerOptions.Builder().setBarcodeFormats(Barcode.FORMAT_QR_CODE).build()
        GmsBarcodeScanning.getClient(this, options).startScan()
            .addOnSuccessListener { pair(it.rawValue.orEmpty()) }
            .addOnFailureListener {
                tell("The scanner isn't ready yet. Android may still be downloading it, so try again in a minute.")
            }
    }

    private fun pair(code: String) {
        if (isPairing) return
        isPairing = true
        update()
        val app = applicationContext
        thread(name = "relay-pair") {
            val problem = CodePairing.pair(app, code)
            runOnUiThread {
                isPairing = false
                update()
                if (problem != null) tell(problem)
            }
        }
    }

    private fun tell(message: String) {
        if (isFinishing || isDestroyed) return
        AlertDialog.Builder(this).setMessage(message).setPositiveButton("OK", null).show()
    }

    private fun button(action: () -> Unit) = Button(this).apply { setOnClickListener { action() } }

    private fun hasAll(permissions: Array<String>) =
        permissions.all { checkSelfPermission(it) == PackageManager.PERMISSION_GRANTED }

    private fun component() = ComponentName(this, RelayListener::class.java)

    private fun update() {
        val hasAccess = getSystemService(NotificationManager::class.java).isNotificationListenerAccessGranted(component())
        val inBackground = getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName)
        val paired = Pairing.isPaired(this)
        val hasCalls = hasAll(callPermissions)
        val hasTexts = hasAll(textPermissions)
        val hasCallControl = getSystemService(TelecomManager::class.java).hasManageOngoingCallsPermission()
        status.text = when {
            !hasAccess -> "Turn on notification access so Relay can show and reply to notifications on your Mac."
            !paired -> "On your Mac, open Relay and click Pair phone. Then scan the code it shows."
            !hasCallControl -> "To use calls, connect a USB cable to your Mac once and click Allow calls there."
            RelayListener.current?.isMacConnected == true -> "Connected to your Mac."
            else -> "Paired. Waiting for your Mac on this Wi-Fi."
        }
        access.text = if (hasAccess) "Notification access: on" else "1. Turn on notification access"
        scan.text = when {
            isPairing -> "Pairing…"
            paired -> "Scan a new code"
            else -> "Scan the code on your Mac"
        }
        scan.isEnabled = hasAccess && !isPairing
        battery.text = if (inBackground) "Runs in background: on" else "2. Allow running in background"
        battery.isEnabled = !inBackground
        calls.text = if (hasCalls) "Calls and contacts: on" else "3. Allow calls and contacts"
        calls.isEnabled = !hasCalls
        texts.text = if (hasTexts) "Texts: on" else "4. Allow texts"
        texts.isEnabled = !hasTexts
        val hasAlerts = Alerts.isAllowed(this)
        alerts.text = if (hasAlerts) "Links and Ring my phone: on" else "5. Allow links and Ring my phone"
        alerts.isEnabled = !hasAlerts
        unpair.text = if (paired) "Unpair this Mac" else "Not paired with a Mac"
        unpair.isEnabled = paired
    }
}
