package local.relay.companion

import android.annotation.SuppressLint
import android.app.Activity
import android.app.PendingIntent
import android.app.StatusBarManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Bundle
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import android.widget.Toast

/** "Send to Mac" in Quick Settings. Does nothing until it's tapped. */
class SendTile : TileService() {
    override fun onTileAdded() = save(this, true)
    override fun onTileRemoved() = save(this, false)

    override fun onStartListening() {
        save(this, true)
        // It's a button, not something that's on or off.
        qsTile?.apply { state = Tile.STATE_INACTIVE; updateTile() }
    }

    override fun onClick() = if (isLocked) unlockAndRun(::open) else open()

    private fun open() = startActivityAndCollapse(PendingIntent.getActivity(
        this, 0, Intent(this, CopyActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        PendingIntent.FLAG_IMMUTABLE))

    companion object {
        private fun prefs(context: Context) = context.getSharedPreferences("tile", Context.MODE_PRIVATE)
        private fun save(context: Context, isAdded: Boolean) =
            prefs(context).edit().putBoolean("added", isAdded).apply()

        /** Android has no way to ask, but tells Relay when it changes. */
        fun isAdded(context: Context) = prefs(context).getBoolean("added", false)

        /** Android asks whether it may be added. */
        @SuppressLint("WrongConstant")
        fun add(activity: Activity, done: (Boolean) -> Unit) =
            activity.getSystemService(StatusBarManager::class.java).requestAddTileService(
                ComponentName(activity, SendTile::class.java), activity.getString(R.string.send_to_mac),
                Icon.createWithResource(activity, R.drawable.ic_clipboard), activity.mainExecutor,
            ) { result ->
                val isAdded = result == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED ||
                    result == StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED
                if (isAdded) save(activity, true)
                done(isAdded)
            }
    }
}

/** Invisible. Android only lets a screen with the focus read the clipboard, so the tile opens this one for a moment. */
class CopyActivity : Activity() {
    private var hasRead = false

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        // Only for a tap, not when Android recreates it.
        if (state != null) finish()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (!hasFocus || hasRead || isFinishing) return
        hasRead = true
        val app = applicationContext
        Outbox.copyClipboard(this) { _, message -> Toast.makeText(app, message, Toast.LENGTH_SHORT).show() }
        finish()
    }
}
