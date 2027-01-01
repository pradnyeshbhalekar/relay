package local.relay.companion

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.util.concurrent.CompletableFuture
import kotlin.concurrent.thread

/** A file from the Mac on its way to Downloads. Other apps can't see it until it's complete. */
class IncomingFile(private val context: Context, val id: String, name: String) {
    private val resolver = context.contentResolver
    val name = name.replace(Regex("[/\\\\\\p{Cntrl}]"), "_").trimStart('.').ifBlank { "File" }
    val type = MimeTypeMap.getSingleton()
        .getMimeTypeFromExtension(name.substringAfterLast('.', "").lowercase()) ?: "application/octet-stream"
    val uri: Uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, ContentValues().apply {
        put(MediaStore.MediaColumns.DISPLAY_NAME, this@IncomingFile.name)
        put(MediaStore.MediaColumns.MIME_TYPE, type)
        put(MediaStore.MediaColumns.IS_PENDING, 1)
    }) ?: throw IOException("No place to save it")
    private val output: OutputStream
    private var size = 0L

    init {
        try {
            output = resolver.openOutputStream(uri) ?: throw IOException("Can't write")
        } catch (error: Exception) {
            resolver.delete(uri, null, null)
            throw error
        }
    }

    fun add(data: ByteArray) {
        output.write(data)
        size += data.size
    }

    fun finish(expected: Long) {
        output.close()
        if (size != expected) throw IOException("Incomplete")
        resolver.update(uri, ContentValues().apply { put(MediaStore.MediaColumns.IS_PENDING, 0) }, null, null)
        Alerts.showFile(context, uri, name, type)
    }

    fun discard() {
        runCatching { output.close() }
        runCatching { resolver.delete(uri, null, null) }
    }
}

/** A shared file, already open because Android only lets Relay read it while the Share menu is up. */
class OutgoingFile(
    val name: String,
    /** In bytes, as far as its app knows. Null for some files that are still in the cloud. */
    val size: Long?,
    val stream: InputStream,
) {
    enum class Result { SENT, REFUSED, UNREADABLE }

    @Volatile var isCancelled = false
        private set
    /** The Mac's answer that sending is waiting for, if it's fine to stop waiting. */
    @Volatile private var answer: CompletableFuture<Boolean>? = null

    fun waitFor(answer: CompletableFuture<Boolean>?) {
        this.answer = answer
        if (isCancelled) answer?.complete(false)
    }

    fun cancel() {
        isCancelled = true
        answer?.complete(false)
        // Also ends a read that's waiting for a download.
        thread(name = "relay-cancel") { close() }
    }

    fun close() { runCatching { stream.close() } }

    companion object {
        /** Null if it can't be read. */
        fun open(context: Context, uri: Uri): OutgoingFile? = runCatching {
            // Never a plain path, which could point at Relay's own private files.
            if (uri.scheme != "content") return null
            var name: String? = null
            var size: Long? = null
            context.contentResolver
                .query(uri, arrayOf(OpenableColumns.DISPLAY_NAME, OpenableColumns.SIZE), null, null, null)
                ?.use { row ->
                    if (!row.moveToFirst()) return@use
                    name = row.getColumnIndex(OpenableColumns.DISPLAY_NAME).takeIf { it >= 0 }?.let(row::getString)
                    // Some apps say 0 when they don't know.
                    size = row.getColumnIndex(OpenableColumns.SIZE).takeIf { it >= 0 && !row.isNull(it) }
                        ?.let(row::getLong)?.takeIf { it > 0 }
                }
            context.contentResolver.openInputStream(uri)?.let { OutgoingFile(name ?: "File", size, it) }
        }.getOrNull()

        /** A page scanned in Relay itself. */
        fun open(scan: File, name: String): OutgoingFile? =
            runCatching { OutgoingFile(name, scan.length(), scan.inputStream()) }.getOrNull()
    }
}
