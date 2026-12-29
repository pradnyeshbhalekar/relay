package local.relay.companion

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import android.widget.Toast

/** "Open on Mac" in Android's Share menu. It has no screen of its own. */
class ShareActivity : Activity() {
    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        // Apps often share a title along with the link.
        val shared = intent.takeIf { it.action == Intent.ACTION_SEND }?.getStringExtra(Intent.EXTRA_TEXT).orEmpty()
        val link = Regex("https?://\\S+", RegexOption.IGNORE_CASE).find(shared)?.value
            ?.takeIf { Alerts.webLink(it) != null }
        val message = when {
            link == null -> "There's no web link to open"
            RelayListener.current?.openOnMac(link) == true -> "Sent to your Mac"
            else -> "Your Mac isn't connected"
        }
        Toast.makeText(this, message, Toast.LENGTH_SHORT).show()
        finish()
    }
}
