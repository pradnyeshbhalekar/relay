package local.relay.companion

import android.telecom.Call
import android.telecom.InCallService
import android.telecom.TelecomManager
import android.telecom.VideoProfile
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap

/**
 * Android starts this during phone calls, once "manage ongoing calls" is allowed.
 * The phone's own call screen keeps working. Nothing here is saved or logged.
 */
class CallService : InCallService() {
    companion object {
        @Volatile private var current: CallService? = null

        /** Calls in progress. A conference counts as one call. */
        fun list(): JSONArray {
            val service = current ?: return JSONArray()
            return JSONArray(service.ids.keys.filter { it.parent == null }.mapNotNull { call ->
                val state = stateName(call) ?: return@mapNotNull null
                JSONObject().put("id", service.ids[call]).put("state", state).put("number", number(call))
            })
        }

        /** Returns null if it worked, or the name of the error to show on the Mac. */
        fun answer(id: String): String? {
            val call = ringing(id) ?: return "notRinging"
            call.answer(VideoProfile.STATE_AUDIO_ONLY)
            return null
        }

        fun decline(id: String): String? {
            // Checked here too, so a call you just answered on the phone is never cut off.
            val call = ringing(id) ?: return "notRinging"
            call.reject(Call.REJECT_REASON_DECLINED)
            return null
        }

        fun hangUp(id: String): String? {
            val call = find(id) ?: return "notOnCall"
            if (stateName(call) !in setOf("calling", "active", "held")) return "notOnCall"
            call.disconnect()
            return null
        }

        private fun find(id: String) = current?.ids?.entries?.firstOrNull { it.value == id }?.key

        private fun ringing(id: String) = find(id)?.takeIf { stateName(it) == "ringing" }

        private fun stateName(call: Call) = when (call.details.state) {
            Call.STATE_RINGING, Call.STATE_SIMULATED_RINGING -> "ringing"
            Call.STATE_CONNECTING, Call.STATE_DIALING, Call.STATE_SELECT_PHONE_ACCOUNT,
            Call.STATE_PULLING_CALL -> "calling"
            Call.STATE_ACTIVE -> "active"
            Call.STATE_HOLDING -> "held"
            else -> null
        }

        /** Empty if the caller hides their number. */
        private fun number(call: Call): String {
            val details = call.details
            val handle = details.handle ?: return ""
            val isShown = details.handlePresentation == TelecomManager.PRESENTATION_ALLOWED
            return if (isShown && handle.scheme == "tel") handle.schemeSpecificPart.orEmpty() else ""
        }
    }

    private val ids = ConcurrentHashMap<Call, String>()

    private val callback = object : Call.Callback() {
        override fun onStateChanged(call: Call, state: Int) = changed()
        override fun onDetailsChanged(call: Call, details: Call.Details) = changed()
        override fun onParentChanged(call: Call, parent: Call?) = changed()
    }

    override fun onCallAdded(call: Call) {
        ids[call] = UUID.randomUUID().toString()
        current = this
        call.registerCallback(callback)
        changed()
    }

    override fun onCallRemoved(call: Call) {
        call.unregisterCallback(callback)
        ids.remove(call)
        changed()
    }

    override fun onDestroy() {
        if (current === this) current = null
        changed()
        super.onDestroy()
    }

    private fun changed() { RelayListener.current?.callsChanged() }
}
