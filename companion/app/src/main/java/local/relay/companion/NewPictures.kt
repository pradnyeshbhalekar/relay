package local.relay.companion

import android.content.ContentResolver
import android.content.Context
import android.database.ContentObserver
import android.database.Cursor
import android.os.Bundle
import android.os.Handler
import android.os.SystemClock
import android.provider.MediaStore
import android.provider.MediaStore.Images.Media
import android.util.Base64
import org.json.JSONObject

/**
 * Tells the Mac about screenshots and photos as they're made, if phone files are allowed. Android says when something
 * changes, so this never looks by itself. Only used on [handler]'s thread.
 */
class NewPictures(
    private val context: Context,
    private val handler: Handler,
    private val reply: (JSONObject) -> Unit,
) {
    private companion object {
        /** Long enough for a burst to end, but not for waiting on one that doesn't. */
        const val QUIET = 1_200L
        const val LONGEST_WAIT = 4_000L
        const val BETWEEN = 3_000L
        const val AT_ONCE = 3
        const val LOOK_AT = 50
        const val SIDE = 320
        const val BYTES = 30_000
    }

    private val place = Media.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
    private var wanted = emptySet<String>()
    private var isWatching = false
    /** The newest picture from before watching began. */
    private var first = 0L
    /** In seconds. A file with an older date was only moved or copied here. */
    private var began = 0L
    private val done = LinkedHashSet<Long>()
    private var firstChange = 0L
    private var lastLook = 0L
    private val look = Runnable { runCatching { look() } }

    private val observer = object : ContentObserver(handler) {
        override fun onChange(selfChange: Boolean) {
            val now = SystemClock.uptimeMillis()
            if (!handler.hasCallbacks(look)) firstChange = now
            handler.removeCallbacks(look)
            handler.postAtTime(look, maxOf(minOf(now + QUIET, firstChange + LONGEST_WAIT), lastLook + BETWEEN))
        }
    }

    fun watch(screenshots: Boolean, photos: Boolean) {
        val new = setOfNotNull("screenshot".takeIf { screenshots }, "photo".takeIf { photos })
        if (new == wanted) return
        // Ones that are on their way still count, but older ones of a kind that's new don't.
        if (handler.hasCallbacks(look)) { handler.removeCallbacks(look); runCatching { look() } }
        wanted = new
        if (isWatching && new.isNotEmpty()) begin()
        update()
    }

    /** Also after phone files were turned on or off. */
    fun update() {
        val isOn = wanted.isNotEmpty() && PhoneFiles.isAllowed()
        if (isOn == isWatching) return
        isWatching = isOn
        if (isOn) {
            begin()
            context.contentResolver.registerContentObserver(place, true, observer)
        } else {
            context.contentResolver.unregisterContentObserver(observer)
            handler.removeCallbacks(look)
        }
    }

    private fun begin() {
        began = System.currentTimeMillis() / 1000
        done.clear()
        // One that's still being saved was made before this too.
        first = query(arrayOf(Media._ID), "1", 1, withPending = true) { it.getLong(0) }.firstOrNull() ?: 0
    }

    private class Picture(val id: Long, val path: String, val name: String, val kind: String)

    private fun look() {
        if (!isWatching) return
        lastLook = SystemClock.uptimeMillis()
        val columns = arrayOf(Media._ID, Media.RELATIVE_PATH, Media.DISPLAY_NAME, Media.OWNER_PACKAGE_NAME)
        val new = query(
            columns, "${Media._ID} > $first AND ${Media.IS_PENDING} = 0 AND ${Media.DATE_MODIFIED} >= ${began - 1}", LOOK_AT
        ) { row ->
            val id = row.getLong(0)
            if (!done.add(id)) return@query null
            val folder = row.getString(1).orEmpty()
            val name = row.getString(2).orEmpty()
            val kind = kind(folder).takeIf { row.getString(3) != context.packageName } ?: return@query null
            Picture(id, folder + name, name, kind)
        }.filterNotNull().filter { it.kind in wanted }.take(AT_ONCE)
        while (done.size > LOOK_AT * 4) done.remove(done.first())
        // Oldest first, as they were made.
        for (picture in new.reversed()) runCatching { send(picture) }
    }

    /** Null for pictures from other places, such as chats and downloads. */
    private fun kind(folder: String): String? {
        val parts = folder.lowercase().split('/').filter { it.isNotEmpty() }
        return when {
            parts.firstOrNull() == "android" -> null
            "screenshots" in parts -> "screenshot"
            parts.take(2) == listOf("dcim", "camera") -> "photo"
            else -> null
        }
    }

    private fun send(picture: Picture) {
        // The same rules as for the files that the Mac asks for. It may also be gone already.
        val file = PhoneFiles.find(picture.path)
        if (!file.isFile) return
        val data = try { PhoneFiles.picture(picture.path, SIDE, BYTES) } catch (_: Exception) { null }
        reply(JSONObject().put("type", "newPicture").put("path", picture.path).put("name", picture.name)
            .put("size", file.length()).put("kind", picture.kind)
            .put("data", data?.let { Base64.encodeToString(it, Base64.NO_WRAP) } ?: JSONObject.NULL))
    }

    /** Newest first. */
    private fun <T> query(
        columns: Array<String>, where: String, most: Int, withPending: Boolean = false, read: (Cursor) -> T,
    ): List<T> {
        val how = Bundle().apply {
            putString(ContentResolver.QUERY_ARG_SQL_SELECTION, where)
            putString(ContentResolver.QUERY_ARG_SQL_SORT_ORDER, "${Media._ID} DESC")
            putInt(ContentResolver.QUERY_ARG_LIMIT, most)
            if (withPending) putInt(MediaStore.QUERY_ARG_MATCH_PENDING, MediaStore.MATCH_INCLUDE)
        }
        return context.contentResolver.query(place, columns, how, null)?.use { rows ->
            buildList { while (size < most && rows.moveToNext()) add(read(rows)) }
        }.orEmpty()
    }
}
