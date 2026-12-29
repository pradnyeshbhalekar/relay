package local.relay.companion

import android.Manifest
import android.annotation.SuppressLint
import android.app.Activity
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.Uri
import android.provider.Telephony
import android.telephony.SmsManager
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/** Reads recent texts, including RCS chats, and sends SMS. Nothing here is saved or logged. */
object Texts {
    val CHANGES: Uri = Uri.parse("content://mms-sms/")
    private const val LATEST = 50
    private const val LONGEST = 1000

    private class Message(
        val id: String, val thread: Long, val date: Long, val isMine: Boolean, val hasFailed: Boolean, val text: String)

    fun canRead(context: Context) = isAllowed(context, Manifest.permission.READ_SMS)

    private fun isAllowed(context: Context, permission: String) =
        context.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    /** The latest texts, grouped by conversation, newest conversation first. Doesn't mark anything as read. */
    fun latest(context: Context): JSONObject {
        val chats = JSONArray()
        val message = JSONObject().put("type", "texts").put("chats", chats)
        if (!canRead(context)) return message.put("allowed", false)
        val messages = (sms(context) + mms(context)).sortedByDescending { it.date }.take(LATEST)
        val people = people(context, messages.map { it.thread }.toSet())
        for ((thread, items) in messages.groupBy { it.thread }) {
            val numbers = people[thread].orEmpty()
            if (numbers.isEmpty()) continue
            chats.put(JSONObject()
                .put("id", thread.toString())
                .put("numbers", JSONArray(numbers))
                .put("messages", JSONArray(items.reversed().map {
                    JSONObject().put("id", it.id).put("text", it.text).put("date", it.date)
                        .put("isMine", it.isMine).put("hasFailed", it.hasFailed)
                })))
        }
        return message.put("allowed", true)
    }

    private fun sms(context: Context): List<Message> {
        val found = mutableListOf<Message>()
        val columns = arrayOf("_id", "thread_id", "date", "type", "body")
        context.contentResolver.query(
            Telephony.Sms.CONTENT_URI, columns, "type != ${Telephony.Sms.MESSAGE_TYPE_DRAFT}", null, "date DESC"
        )?.use { rows ->
            while (found.size < LATEST && rows.moveToNext()) {
                val type = rows.getInt(3)
                found += Message(
                    "sms" + rows.getLong(0), rows.getLong(1), rows.getLong(2),
                    type != Telephony.Sms.MESSAGE_TYPE_INBOX, type == Telephony.Sms.MESSAGE_TYPE_FAILED,
                    rows.getString(4).orEmpty())
            }
        }
        return found
    }

    /** Google Messages keeps RCS chats here too. */
    private fun mms(context: Context): List<Message> {
        val found = mutableListOf<Message>()
        val columns = arrayOf("_id", "thread_id", "date", "msg_box")
        context.contentResolver.query(
            Telephony.Mms.CONTENT_URI, columns, "msg_box != ${Telephony.Mms.MESSAGE_BOX_DRAFTS}", null, "date DESC"
        )?.use { rows ->
            while (found.size < LATEST && rows.moveToNext()) {
                val id = rows.getLong(0)
                val box = rows.getInt(3)
                found += Message(
                    "mms$id", rows.getLong(1), rows.getLong(2) * 1000,  // Stored in seconds, unlike SMS.
                    box != Telephony.Mms.MESSAGE_BOX_INBOX, box == Telephony.Mms.MESSAGE_BOX_FAILED,
                    mmsText(context, id))
            }
        }
        return found
    }

    private fun mmsText(context: Context, id: Long): String {
        val texts = mutableListOf<String>()
        var other: String? = null
        context.contentResolver.query(
            Uri.parse("content://mms/$id/part"), arrayOf("_id", "ct", "text"), null, null, null
        )?.use { rows ->
            while (rows.moveToNext()) {
                val type = rows.getString(1).orEmpty()
                when {
                    type == "text/plain" ->
                        texts += rows.getString(2) ?: readPart(context, rows.getLong(0))
                    type.startsWith("application/vnd.gsma.botmessage") ->
                        cardText(rows.getString(2) ?: readPart(context, rows.getLong(0)))?.let { texts += it }
                    type.startsWith("image/") -> other = other ?: "Photo"
                    type.startsWith("video/") -> other = other ?: "Video"
                    type.startsWith("audio/") -> other = other ?: "Audio"
                }
            }
        }
        return texts.filter { it.isNotBlank() }.joinToString("\n").ifEmpty { other ?: "Open this message on the phone" }
    }

    private fun readPart(context: Context, part: Long): String = runCatching {
        context.contentResolver.openInputStream(Uri.parse("content://mms/part/$part"))
            ?.use { it.readNBytes(100_000).toString(Charsets.UTF_8) }
    }.getOrNull().orEmpty()

    /** Businesses send cards as JSON. Finds the first title and description in it. */
    private fun cardText(json: String): String? {
        fun find(value: Any?): String? = when (value) {
            is JSONObject -> {
                val own = listOf("title", "description").map { value.optString(it) }.filter { it.isNotBlank() }
                if (own.isNotEmpty()) own.joinToString("\n")
                else value.keys().asSequence().firstNotNullOfOrNull { find(value.opt(it)) }
            }
            is JSONArray -> (0 until value.length()).firstNotNullOfOrNull { find(value.opt(it)) }
            else -> null
        }
        return runCatching { find(JSONObject(json).opt("message")) }.getOrNull()
    }

    private fun people(context: Context, threads: Set<Long>): Map<Long, List<String>> {
        val found = mutableMapOf<Long, List<String>>()
        context.contentResolver.query(
            Uri.parse("content://mms-sms/conversations?simple=true"), arrayOf("_id", "recipient_ids"), null, null, null
        )?.use { rows ->
            while (rows.moveToNext()) {
                val thread = rows.getLong(0)
                if (thread !in threads) continue
                found[thread] = rows.getString(1).orEmpty().split(" ").mapNotNull { it.toLongOrNull() }
                    .mapNotNull { address(context, it) }
            }
        }
        return found
    }

    private fun address(context: Context, id: Long): String? =
        context.contentResolver.query(
            Uri.parse("content://mms-sms/canonical-address/$id"), null, null, null, null
        )?.use { rows ->
            val column = rows.getColumnIndex("address")
            if (column >= 0 && rows.moveToFirst()) rows.getString(column)?.takeIf { it.isNotBlank() } else null
        }

    /**
     * Sends one SMS, never retrying by itself. Calls `done` once, with null when the network accepted
     * every part, or the name of the error to show on the Mac.
     */
    @SuppressLint("MissingPermission")
    fun send(context: Context, number: String, text: String, done: (String?) -> Unit) {
        if (!Regex("\\+?[0-9]{3,20}").matches(number)) return done("invalidNumber")
        if (!isAllowed(context, Manifest.permission.SEND_SMS)) return done("textsNotAllowed")
        if (text.isBlank() || text.length > LONGEST) return done("textTooLong")

        val sms = context.getSystemService(SmsManager::class.java)
        val parts = sms.divideMessage(text)
        val action = "${context.packageName}.SENT." + UUID.randomUUID()
        var waiting = parts.size
        var error: String? = null
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                if (resultCode != Activity.RESULT_OK) error = when (resultCode) {
                    SmsManager.RESULT_ERROR_NO_SERVICE, SmsManager.RESULT_ERROR_RADIO_OFF -> "noService"
                    else -> "textNotSent"
                }
                waiting -= 1
                if (waiting == 0) {
                    context.unregisterReceiver(this)
                    done(error)
                }
            }
        }
        context.registerReceiver(receiver, IntentFilter(action), Context.RECEIVER_NOT_EXPORTED)
        val results = parts.indices.map {
            PendingIntent.getBroadcast(
                context, it, Intent(action).setPackage(context.packageName),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT)
        }
        try {
            sms.sendMultipartTextMessage(number, null, parts, ArrayList(results), null)
        } catch (problem: Exception) {
            context.unregisterReceiver(receiver)
            throw problem
        }
    }
}
