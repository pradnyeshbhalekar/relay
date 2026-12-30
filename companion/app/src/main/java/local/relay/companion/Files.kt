package local.relay.companion

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.provider.MediaStore
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream

/** A file from the Mac on its way to Downloads. Other apps can't see it until it's complete. */
class IncomingFile(private val context: Context, val id: String, name: String) {
    private val resolver = context.contentResolver
    private val name = name.replace(Regex("[/\\\\\\p{Cntrl}]"), "_").trimStart('.').ifBlank { "File" }
    val type = MimeTypeMap.getSingleton()
        .getMimeTypeFromExtension(name.substringAfterLast('.', "").lowercase()) ?: "application/octet-stream"
    private val uri: Uri = resolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, ContentValues().apply {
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
class OutgoingFile(val name: String, val stream: InputStream) {
    companion object {
        /** Null if it can't be read. */
        fun open(context: Context, uri: Uri): OutgoingFile? = runCatching {
            // Never a plain path, which could point at Relay's own private files.
            if (uri.scheme != "content") return null
            val name = context.contentResolver
                .query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
                ?.use { if (it.moveToFirst()) it.getString(0) else null }
            context.contentResolver.openInputStream(uri)?.let { OutgoingFile(name ?: "File", it) }
        }.getOrNull()
    }
}
