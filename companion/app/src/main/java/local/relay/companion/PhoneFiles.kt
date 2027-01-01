package local.relay.companion

import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.Color
import android.media.ThumbnailUtils
import android.os.Environment
import android.util.Size
import android.webkit.MimeTypeMap
import org.json.JSONArray
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.nio.file.Files
import java.nio.file.LinkOption
import java.nio.file.Path
import java.nio.file.attribute.BasicFileAttributes
import java.text.Normalizer
import java.util.PriorityQueue

/**
 * Lets the Mac look through the shared storage, if that's allowed in Android's settings. It only ever reads. Only this
 * and [NewPictures] use this permission. Paths and names are never logged.
 */
object PhoneFiles {
    const val MOST = 2_000
    private const val PICTURE_SIDE = 160
    private const val PICTURE_BYTES = 15_000

    fun isAllowed() = Environment.isExternalStorageManager()

    /**
     * The file or folder at a [path] from the Mac, or an [IOException] if it isn't one that the Mac may see: nothing
     * outside the shared storage, nothing hidden, and no other app's private folder.
     */
    fun find(path: String): File {
        val root = root()
        val parts = if (path.isEmpty()) emptyList() else path.split('/')
        if (parts.any { it.isEmpty() || it.startsWith('.') || '\u0000' in it }) throw IOException("Not a path")
        // Follows any links, so this is where it really is.
        val file = File(root, path).canonicalFile
        if (file != root && !file.startsWith(root)) throw IOException("Outside")
        val real = file.relativeTo(root).path.split('/').filter { it.isNotEmpty() }
        if (real.any { it.startsWith('.') } || isPrivate(root, real)) throw IOException("Private")
        return file
    }

    /** What's in a folder, newest first, as the Mac expects it. Can take a few seconds. */
    fun list(path: String, isWanted: () -> Boolean = { true }): JSONObject {
        val root = root()
        val folder = find(path)
        val hasPrivate = folder.parentFile == root && isSame(folder, File(root, "Android"), "android")
        // The oldest is on top, to make room for a newer one.
        val newest = PriorityQueue<Entry>(compareBy { it.modified })
        var isCut = false
        Files.newDirectoryStream(folder.toPath()).use { all ->
            for (path in all) {
                if (!isWanted()) throw IOException("No longer needed")
                val entry = entry(path) ?: continue
                if (hasPrivate && isPrivate(root, listOf(folder.name, entry.name))) continue
                newest += entry
                if (newest.size > MOST) { newest.poll(); isCut = true }
            }
        }
        val items = newest.sortedWith(compareByDescending<Entry> { it.modified }.thenBy { it.name })
        return JSONObject().put("items", JSONArray(items.map {
            JSONObject().put("name", it.name).put("folder", it.isFolder).put("size", it.size).put("modified", it.modified)
        })).put("more", isCut)
    }

    fun open(path: String): OutgoingFile {
        val file = find(path)
        // Reading anything else, such as a pipe, could wait forever.
        if (!file.isFile) throw IOException("Not a file")
        return OutgoingFile(file.name, file.length(), file.inputStream())
    }

    /** A small JPEG of an image or video, or null if Android can't make one. */
    fun picture(path: String, side: Int = PICTURE_SIDE, bytes: Int = PICTURE_BYTES): ByteArray? {
        val file = find(path).takeIf { it.isFile } ?: return null
        val type = MimeTypeMap.getSingleton().getMimeTypeFromExtension(file.extension.lowercase()).orEmpty()
        val size = Size(side, side)
        val made = when {
            type.startsWith("image/") -> ThumbnailUtils.createImageThumbnail(file, size, null)
            type.startsWith("video/") -> ThumbnailUtils.createVideoThumbnail(file, size, null)
            else -> return null
        }
        return small(made, side, bytes)
    }

    /** A JPEG of at most [side] pixels and about [bytes], on white where it was see-through. */
    fun small(picture: Bitmap, side: Int = PICTURE_SIDE, bytes: Int = PICTURE_BYTES): ByteArray {
        val scale = minOf(1f, side.toFloat() / maxOf(picture.width, picture.height))
        val width = (picture.width * scale).toInt().coerceAtLeast(1)
        val height = (picture.height * scale).toInt().coerceAtLeast(1)
        val flat = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        Canvas(flat).apply {
            drawColor(Color.WHITE)
            drawBitmap(Bitmap.createScaledBitmap(picture, width, height, true), 0f, 0f, null)
        }
        var data = ByteArray(0)
        for (quality in listOf(80, 60, 40, 20)) {
            data = ByteArrayOutputStream().also { flat.compress(Bitmap.CompressFormat.JPEG, quality, it) }.toByteArray()
            if (data.size <= bytes) break
        }
        return data
    }

    private class Entry(val name: String, val isFolder: Boolean, val size: Long, val modified: Long)

    private fun root() = Environment.getExternalStorageDirectory().canonicalFile

    /** Null for what isn't shown, and for what disappeared in the meantime. */
    private fun entry(path: Path): Entry? {
        val name = path.fileName.toString()
        if (name.startsWith('.')) return null
        val about = try {
            Files.readAttributes(path, BasicFileAttributes::class.java, LinkOption.NOFOLLOW_LINKS)
        } catch (_: IOException) {
            return null
        }
        if (!about.isDirectory && !about.isRegularFile) return null
        return Entry(name, about.isDirectory, if (about.isDirectory) 0 else about.size(), about.lastModifiedTime().toMillis())
    }

    /** Android/data and Android/obb, where other apps keep their own files. */
    private fun isPrivate(root: File, parts: List<String>): Boolean {
        if (parts.size < 2) return false
        val android = File(root, "Android")
        if (!isSame(File(root, parts[0]), android, "android")) return false
        return listOf("data", "obb").any { isSame(File(root, "${parts[0]}/${parts[1]}"), File(android, it), it) }
    }

    /**
     * The phone's storage takes "ANDROID" for "Android", and ignores some characters that can't be seen. So this
     * compares both the names and the folders themselves.
     */
    private fun isSame(file: File, other: File, plainName: String): Boolean {
        val name = Normalizer.normalize(file.name, Normalizer.Form.NFKC).filter(Char::isLetterOrDigit).lowercase()
        return name == plainName || try { Files.isSameFile(file.toPath(), other.toPath()) } catch (_: IOException) { false }
    }
}
