package local.relay.companion

import org.json.JSONObject
import kotlin.math.round

/**
 * What the touchpad still has to tell the Mac. Movement that's waiting is added up instead of lined up, so a slow
 * moment in the network makes the pointer late but never lets it lag behind. Everything keeps its order.
 * Can be used from the screen's thread: [later] runs [flush] on the thread that sends, after some milliseconds.
 */
class TouchQueue(
    private val later: (Long, () -> Unit) -> Unit,
    private val now: () -> Long = { System.nanoTime() / 1_000_000 },
    private val write: (JSONObject) -> Unit,
) {
    private companion object {
        /** At most about 60 a second. */
        const val MOVE_EVERY = 16L
        const val LONGEST_TEXT = 1_000
    }

    private class Motion(val action: String, var x: Float, var y: Float)

    /** Each a [Motion] or a finished message. */
    private val waiting = ArrayDeque<Any>()
    /** Movement goes out with the last plan, unless something else took it along before that. */
    private var isPlanned = false
    private var plan = 0
    private var moved = 0L

    fun move(x: Float, y: Float) = motion("move", x, y)
    fun scroll(x: Float, y: Float) = motion("scroll", x, y)
    fun touch(action: String) = add(JSONObject().put("type", "touch").put("action", action))
    fun key(action: String) = add(JSONObject().put("type", "key").put("action", action))

    fun type(text: String) {
        var start = 0
        while (start < text.length) {
            var end = minOf(start + LONGEST_TEXT, text.length)
            // An emoji is two of these, which belong together.
            if (end < text.length && text[end - 1].isHighSurrogate()) end--
            add(JSONObject().put("type", "type").put("text", text.substring(start, end)))
            start = end
        }
    }

    private fun motion(action: String, x: Float, y: Float) {
        if (!x.isFinite() || !y.isFinite() || (x == 0f && y == 0f)) return
        val (mine, wait) = synchronized(this) {
            val last = waiting.lastOrNull()
            if (last is Motion && last.action == action) { last.x += x; last.y += y } else waiting += Motion(action, x, y)
            if (isPlanned) return
            isPlanned = true
            ++plan to (moved + MOVE_EVERY - now()).coerceIn(0, MOVE_EVERY)
        }
        later(wait) { if (synchronized(this) { isPlanned && plan == mine }) flush() }
    }

    private fun add(message: JSONObject) {
        synchronized(this) { waiting += message }
        later(0, ::flush)
    }

    private fun flush() {
        val ready = synchronized(this) {
            isPlanned = false
            if (waiting.any { it is Motion }) moved = now()
            waiting.toList().also { waiting.clear() }
        }
        for (item in ready) write(if (item is Motion) message(item) else item as JSONObject)
    }

    private fun message(motion: Motion) = JSONObject().put("type", "touch").put("action", motion.action)
        .put("x", short(motion.x)).put("y", short(motion.y))

    private fun short(distance: Float) = round(distance * 1_000.0) / 1_000
}
