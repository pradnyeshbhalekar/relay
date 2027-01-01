package local.relay.companion

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.CallLog.Calls
import org.json.JSONArray
import org.json.JSONObject

/** Reads the phone's list of calls. Nothing here is saved or logged. */
object CallHistory {
    const val PERMISSION = Manifest.permission.READ_CALL_LOG
    val CHANGES: Uri = Calls.CONTENT_URI
    private const val MOST = 100

    /** The rest are voicemails, and calls that the phone blocked without telling you. */
    private val kinds = mapOf(
        Calls.INCOMING_TYPE to "incoming", Calls.ANSWERED_EXTERNALLY_TYPE to "incoming", Calls.OUTGOING_TYPE to "outgoing",
        Calls.MISSED_TYPE to "missed", Calls.REJECTED_TYPE to "declined")

    fun canRead(context: Context) = context.checkSelfPermission(PERMISSION) == PackageManager.PERMISSION_GRANTED

    /** The latest calls, newest first. Doesn't mark missed ones as seen. */
    fun latest(context: Context): JSONObject {
        val entries = JSONArray()
        val message = JSONObject().put("type", "callLog").put("entries", entries)
        if (!canRead(context)) return message.put("allowed", false)
        val columns = arrayOf(Calls._ID, Calls.NUMBER, Calls.NUMBER_PRESENTATION, Calls.TYPE, Calls.DATE, Calls.DURATION)
        val place = Calls.CONTENT_URI.buildUpon().appendQueryParameter(Calls.LIMIT_PARAM_KEY, "$MOST").build()
        context.contentResolver.query(
            place, columns, "${Calls.TYPE} IN (${kinds.keys.joinToString()})", null, "${Calls.DATE} DESC"
        )?.use { rows ->
            while (entries.length() < MOST && rows.moveToNext()) {
                val isHidden = rows.getInt(2) != Calls.PRESENTATION_ALLOWED
                entries.put(JSONObject()
                    .put("id", rows.getLong(0).toString())
                    .put("number", if (isHidden) "" else rows.getString(1).orEmpty())
                    .put("kind", kinds[rows.getInt(3)] ?: continue)
                    .put("when", rows.getLong(4))
                    .put("seconds", rows.getLong(5)))
            }
        }
        return message.put("allowed", true)
    }
}
