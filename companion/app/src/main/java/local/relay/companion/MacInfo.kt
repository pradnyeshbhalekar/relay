package local.relay.companion

import org.json.JSONObject

/** What the connected Mac says about itself. Older versions of Relay on the Mac don't send this. */
data class MacInfo(
    val name: String,
    /** In percent, or null for a Mac without a battery. */
    val battery: Int?,
    val isCharging: Boolean,
    val canRing: Boolean,
    val isRinging: Boolean,
    /** Whether this phone can play, pause and lock it. */
    val hasControls: Boolean = false,
    /** Whether it says what it plays for the card in the notifications. */
    val hasCard: Boolean = false,
    /** Whether this phone can be its touchpad. Null if it has an older version of Relay. */
    val touchpad: Touchpad? = null,
) {
    enum class Touchpad {
        ON, OFF,
        /** macOS doesn't let Relay move the pointer yet. */
        NOT_ALLOWED,
    }

    companion object {
        fun from(message: JSONObject) = MacInfo(
            name = message.optString("name").trim().take(60).ifEmpty { "Mac" },
            battery = message.optInt("battery", -1).takeIf { it in 0..100 },
            isCharging = message.optBoolean("charging"),
            canRing = message.optBoolean("canRing"),
            isRinging = message.optBoolean("ringing"),
            hasControls = message.optBoolean("controls"),
            hasCard = message.optBoolean("card"),
            touchpad = when (message.optString("touchpad")) {
                "on" -> Touchpad.ON
                "off" -> Touchpad.OFF
                "notAllowed" -> Touchpad.NOT_ALLOWED
                else -> null
            },
        )
    }
}
