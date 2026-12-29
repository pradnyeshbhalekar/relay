package local.relay.companion

import android.os.OutcomeReceiver
import android.telecom.Call
import android.telecom.CallEndpoint
import android.telecom.CallEndpointException
import android.telecom.DisconnectCause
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
                    .put("since", call.details.connectTimeMillis)
            })
        }

        /** Where the current call's sound goes, or null if there is no call. */
        fun audio(): JSONObject? {
            val service = current ?: return null
            if (service.ids.isEmpty()) return null
            return JSONObject()
                .put("speaker", service.endpoint?.endpointType == CallEndpoint.TYPE_SPEAKER)
                .put("muted", service.isMuted)
                .put("hasSpeaker", service.endpoints.any { it.endpointType == CallEndpoint.TYPE_SPEAKER })
        }

        fun setMuted(isOn: Boolean): String? {
            val service = current?.takeIf { it.ids.isNotEmpty() } ?: return "notOnCall"
            service.setMuted(isOn)
            return null
        }

        /** Calls `done` once, with null if the sound moved, or the name of the error to show on the Mac. */
        fun setSpeaker(isOn: Boolean, done: (String?) -> Unit) {
            val service = current?.takeIf { it.ids.isNotEmpty() } ?: return done("notOnCall")
            val isSpeaker = { endpoint: CallEndpoint -> endpoint.endpointType == CallEndpoint.TYPE_SPEAKER }
            val target = if (isOn) service.endpoints.firstOrNull(isSpeaker) else {
                // Back to where the sound was, such as headphones, or else the earpiece.
                service.endpoints.firstOrNull { it == service.beforeSpeaker }
                    ?: service.endpoints.firstOrNull { it.endpointType == CallEndpoint.TYPE_EARPIECE }
                    ?: service.endpoints.firstOrNull { !isSpeaker(it) }
            }
            if (target == null) return done("audioNotChanged")
            service.requestCallEndpointChange(target, service.mainExecutor,
                object : OutcomeReceiver<Void, CallEndpointException> {
                    override fun onResult(result: Void?) = done(null)
                    override fun onError(error: CallEndpointException) = done("audioNotChanged")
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

    @Volatile private var endpoint: CallEndpoint? = null
    @Volatile private var beforeSpeaker: CallEndpoint? = null
    @Volatile private var endpoints = emptyList<CallEndpoint>()
    @Volatile private var isMuted = false

    override fun onCallEndpointChanged(callEndpoint: CallEndpoint) {
        endpoint = callEndpoint
        if (callEndpoint.endpointType != CallEndpoint.TYPE_SPEAKER) beforeSpeaker = callEndpoint
        changed()
    }

    override fun onAvailableCallEndpointsChanged(availableEndpoints: List<CallEndpoint>) {
        endpoints = availableEndpoints
        changed()
    }

    override fun onMuteStateChanged(isMuted: Boolean) {
        this.isMuted = isMuted
        changed()
    }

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
        val details = call.details
        // Declined calls and ones answered on another device have a different cause.
        if (details.callDirection == Call.Details.DIRECTION_INCOMING &&
            details.disconnectCause?.code == DisconnectCause.MISSED) {
            RelayListener.current?.callMissed(number(call))
        }
    }

    override fun onDestroy() {
        if (current === this) current = null
        changed()
        super.onDestroy()
    }

    private fun changed() { RelayListener.current?.callsChanged() }
}
