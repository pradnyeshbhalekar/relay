package local.relay.companion

import android.content.Context
import android.content.Intent
import android.net.Uri
import org.json.JSONArray
import org.json.JSONObject

/** The last few files and texts that went between the phone and the Mac. Never holds what a text said. */
object Recent {
    /** [file] is null for copied text. [time] is in milliseconds. */
    data class Item(
        val file: String?,
        val isFromMac: Boolean,
        val time: Long,
        /** Where a received file is in Downloads. Null for anything else. */
        val place: String? = null,
    )

    private const val MOST = 5
    private const val SAVED = "items"
    private var items: List<Item>? = null

    private fun prefs(context: Context) = context.getSharedPreferences("recent", Context.MODE_PRIVATE)

    @Synchronized
    fun list(context: Context): List<Item> = items ?: read(context).also { items = it }

    /** Only for things that have arrived. */
    @Synchronized
    fun add(context: Context, file: String?, isFromMac: Boolean, place: Uri? = null) {
        // Something can finish just after you unpair.
        if (!Pairing.isPaired(context)) return
        val new = Item(file?.take(200), isFromMac, System.currentTimeMillis(), place?.toString())
        val old = list(context)
        // Copying automatically would otherwise fill the list with the same line.
        val isRepeat = file == null && old.firstOrNull()?.let { it.file == null && it.isFromMac == isFromMac } == true
        save(context, (listOf(new) + if (isRepeat) old.drop(1) else old).take(MOST))
    }

    @Synchronized
    fun clear(context: Context) = save(context, emptyList())

    /** Opens a received file in another app. Returns null if that worked, or what to tell the user. */
    fun open(context: Context, item: Item): String? {
        val place = item.place?.let(Uri::parse) ?: return null
        val isThere = runCatching { context.contentResolver.openFileDescriptor(place, "r")?.use { true } }.getOrNull()
        if (isThere != true) return "That file isn't on this phone anymore."
        return try {
            context.startActivity(Intent(Intent.ACTION_VIEW)
                .setDataAndType(place, context.contentResolver.getType(place))
                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION))
            null
        } catch (_: Exception) {
            "This phone has no app that can open it. It's in Downloads."
        }
    }

    private fun save(context: Context, new: List<Item>) {
        items = new
        val saved = JSONArray(new.map {
            JSONObject().put("file", it.file ?: JSONObject.NULL).put("fromMac", it.isFromMac).put("time", it.time)
                .put("place", it.place ?: JSONObject.NULL)
        })
        prefs(context).edit().putString(SAVED, saved.toString()).apply()
    }

    private fun read(context: Context): List<Item> = runCatching {
        val saved = JSONArray(prefs(context).getString(SAVED, "[]"))
        (0 until saved.length()).map { saved.getJSONObject(it) }.map {
            Item(
                if (it.isNull("file")) null else it.getString("file"), it.getBoolean("fromMac"), it.getLong("time"),
                if (it.isNull("place")) null else it.getString("place"))
        }
    }.getOrDefault(emptyList())
}
