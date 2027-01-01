package local.relay.companion

import android.os.Process
import android.util.Base64
import org.json.JSONObject
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.LinkedBlockingQueue
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import kotlin.concurrent.thread

/**
 * Answers one connected Mac that looks through this phone's files. All of it happens on threads of its own, so that a
 * slow folder or picture can't hold up a call.
 */
class FileRequests(
    private val isAway: Boolean,
    private val reply: (JSONObject) -> Unit,
    private val confirm: (request: JSONObject, error: String?) -> Unit,
    /** Returns when the Mac has the whole file, or won't. */
    private val deliver: (file: OutgoingFile, fetch: String, isQuiet: Boolean) -> Unit,
) {
    private class Fetch {
        var file: OutgoingFile? = null
        var isCancelled = false

        /** False if it was cancelled before it was open. */
        @Synchronized fun opened(new: OutgoingFile): Boolean { file = new; return !isCancelled }
        @Synchronized fun cancel() { isCancelled = true; file?.cancel() }
    }

    private val looking = workers(1)
    private val drawing = workers(2)
    private val sending = workers(1)
    private val fetches = ConcurrentHashMap<String, Fetch>()
    @Volatile private var isClosed = false

    private fun workers(count: Int) = ThreadPoolExecutor(count, count, 20, TimeUnit.SECONDS, LinkedBlockingQueue()) { work ->
        thread(start = false, name = "relay-browse") {
            Process.setThreadPriority(Process.THREAD_PRIORITY_BACKGROUND)
            work.run()
        }
    }.apply { allowCoreThreadTimeOut(true) }

    fun list(request: JSONObject) = answer(looking, request, "folderUnreadable") {
        val path = request.getString("path")
        reply(PhoneFiles.list(path) { !isClosed }
            .put("type", "fileList").put("id", request.getString("id")).put("path", path))
    }

    fun picture(request: JSONObject) = answer(drawing, request, "noThumbnail") {
        val picture = PhoneFiles.picture(request.getString("path")) ?: throw Exception("No picture")
        reply(JSONObject().put("type", "thumbnail").put("id", request.getString("id"))
            .put("data", Base64.encodeToString(picture, Base64.NO_WRAP)))
    }

    /** Confirms once it's open, and then sends it after the ones that were asked for earlier. */
    fun fetch(request: JSONObject) {
        val id = request.getString("fetch")
        // For a picture that the Mac gets by itself.
        val isQuiet = request.optBoolean("quiet")
        val fetch = Fetch()
        fetches[id] = fetch
        answer(looking, request, "folderUnreadable", failed = { fetches.remove(id, fetch) }) {
            val file = PhoneFiles.open(request.getString("path"))
            if (!fetch.opened(file)) { file.close(); throw Exception("Cancelled") }
        }
        // Comes after the confirmation, so the Mac knows that it's on its way.
        looking.execute {
            val file = fetch.file?.takeIf { !it.isCancelled } ?: return@execute
            // Refused when the Mac has just left.
            runCatching {
                sending.execute {
                    try { if (!file.isCancelled) deliver(file, id, isQuiet) } finally { file.close(); fetches.remove(id, fetch) }
                }
            }.onFailure { file.close() }
        }
    }

    fun cancel(id: String) { fetches.remove(id)?.cancel() }

    fun close() {
        isClosed = true
        listOf(looking, drawing, sending).forEach { it.shutdownNow() }
        fetches.values.forEach { it.cancel() }
    }

    private fun answer(
        on: ThreadPoolExecutor, request: JSONObject, error: String, failed: () -> Unit = {}, action: () -> Unit,
    ) = on.execute {
        // Looked up every time, because it can be turned off while the Mac is connected.
        val problem = if (isAway) "homeOnly" else if (!PhoneFiles.isAllowed()) "filesNotAllowed" else try {
            action()
            null
        } catch (_: Exception) {
            error
        } catch (_: OutOfMemoryError) {
            error
        }
        if (problem != null) failed()
        confirm(request, problem)
    }
}
