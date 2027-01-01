package local.relay.companion

import android.os.Handler
import android.os.Looper
import kotlin.math.hypot

/** What the fingers on the touchpad mean, for the Mac. Distances are in dp. */
interface TouchTarget {
    fun move(x: Float, y: Float)
    fun scroll(x: Float, y: Float)
    /** "click", "rightClick", "down" or "up". */
    fun touch(action: String)
    /** A light tap that you can feel. */
    fun feel(isDrag: Boolean)
}

/**
 * Turns fingers into movement, scrolling, clicks and drags, like a Mac's own touchpad. Only used on the screen's thread.
 *
 * A tap becomes a click a moment later, because it's a drag if the finger comes back and stays. A finger that hasn't
 * moved further than [slop] may still be tapping, so its movement is held back, and handed out bit by bit once it's clear
 * that it isn't. That way a tap doesn't shift the pointer, and the pointer doesn't jump when a movement begins.
 */
class TouchGestures(private val slop: Float, private val target: TouchTarget) {
    private companion object {
        /** In milliseconds. A finger that stays longer isn't tapping. */
        const val TAP = 250L
        const val TWO_FINGER_TAP = 300L
        /** How long a tap waits for the finger to come back. */
        const val AGAIN = 200L
        const val NEAR = 64f
        /** How much of what was held back goes out with each movement. */
        const val SHARE = 0.3f
    }

    private enum class Mode { NONE, MAYBE_TAP, MOVING, DRAGGING, MAYBE_TWO_TAP, SCROLLING,
        /** One finger is left of two. It may just be slow to leave, so it only counts once it has really moved. */
        LEFT_OVER }

    private class Finger(val startX: Float, val startY: Float) { var x = startX; var y = startY }

    private val timer = Handler(Looper.getMainLooper())
    private val fingers = LinkedHashMap<Long, Finger>()
    private var mode = Mode.NONE
    private var began = 0L
    private var heldX = 0f
    private var heldY = 0f

    /** A tap that hasn't become a click yet, and where it was. */
    private var hasTapped = false
    private var tapX = 0f
    private var tapY = 0f
    /** The finger on the surface came back after that tap. */
    private var isAgain = false

    private val becomesClick = Runnable { settle() }
    private val becomesDrag = Runnable { startDrag() }

    /** Sends a click that's still waiting, before something else happens. */
    fun settle() {
        timer.removeCallbacks(becomesClick)
        timer.removeCallbacks(becomesDrag)
        isAgain = false
        if (!hasTapped) return
        hasTapped = false
        target.touch("click")
    }

    fun down(id: Long, x: Float, y: Float, time: Long) {
        fingers[id] = Finger(x, y)
        if (fingers.size == 1) {
            val isBack = hasTapped && hypot(x - tapX, y - tapY) <= NEAR
            if (isBack) timer.removeCallbacks(becomesClick) else settle()
            isAgain = isBack
            if (isBack) timer.postDelayed(becomesDrag, TAP)
            began = time
            hold()
            mode = Mode.MAYBE_TAP
        } else if (mode != Mode.DRAGGING) {
            settle()
            if (mode == Mode.MOVING) payAll()
            if (mode == Mode.SCROLLING) return
            mode = if (mode == Mode.MAYBE_TAP && fingers.size == 2) Mode.MAYBE_TWO_TAP else Mode.SCROLLING
            hold()
        }
    }

    /** Where all fingers are now. */
    fun move(places: Map<Long, Pair<Float, Float>>, time: Long) {
        if (fingers.isEmpty()) return
        val isScroll = mode == Mode.SCROLLING || mode == Mode.MAYBE_TWO_TAP
        var x = 0f
        var y = 0f
        // While dragging, more fingers than the first don't change anything.
        fingers.entries.forEachIndexed { index, (id, finger) ->
            val (newX, newY) = places[id] ?: return@forEachIndexed
            if (isScroll || index == 0) { x += newX - finger.x; y += newY - finger.y }
            finger.x = newX
            finger.y = newY
        }
        if (isScroll) { x /= fingers.size; y /= fingers.size }
        if (x == 0f && y == 0f && mode != Mode.MAYBE_TWO_TAP) return
        heldX += x
        heldY += y
        val isFar = hypot(heldX, heldY) > slop
        val isSlow = time - began > TAP
        when (mode) {
            Mode.NONE -> Unit
            Mode.MAYBE_TAP -> when {
                // Without having gone far it becomes a drag by itself.
                isAgain -> if (isFar) { startDrag(); pay(0f, 0f) }
                isFar || isSlow -> { mode = Mode.MOVING; pay(0f, 0f) }
            }
            Mode.LEFT_OVER -> if (isFar) { mode = Mode.MOVING; pay(0f, 0f) }
            Mode.MAYBE_TWO_TAP -> when {
                isFar || isSlow || fingers.values.any { hypot(it.x - it.startX, it.y - it.startY) > slop } ->
                    if (fingers.size == 1) leaveOne() else { mode = Mode.SCROLLING; pay(0f, 0f) }
            }
            Mode.MOVING, Mode.DRAGGING, Mode.SCROLLING -> { heldX -= x; heldY -= y; pay(x, y) }
        }
    }

    fun up(id: Long, time: Long) {
        val finger = fingers.remove(id) ?: return
        if (fingers.isNotEmpty()) {
            if (mode == Mode.SCROLLING) {
                payAll()
                if (fingers.size == 1) leaveOne()
            }
            return
        }
        when (mode) {
            Mode.MAYBE_TAP -> when {
                isAgain -> { target.feel(isDrag = false); settle(); target.touch("click") }
                time - began <= TAP -> {
                    target.feel(isDrag = false)
                    hasTapped = true
                    tapX = finger.x
                    tapY = finger.y
                    timer.postDelayed(becomesClick, AGAIN)
                }
            }
            Mode.MAYBE_TWO_TAP -> if (time - began <= TWO_FINGER_TAP) { target.feel(isDrag = false); target.touch("rightClick") }
            Mode.MOVING, Mode.SCROLLING -> payAll()
            Mode.DRAGGING -> { payAll(); target.touch("up") }
            Mode.NONE, Mode.LEFT_OVER -> Unit
        }
        mode = Mode.NONE
        hold()
    }

    /** Android took the touch away, or the touchpad closes. What was done before that still counts. */
    fun cancel() {
        settle()
        if (mode == Mode.DRAGGING) target.touch("up")
        fingers.clear()
        mode = Mode.NONE
        hold()
    }

    private fun startDrag() {
        timer.removeCallbacks(becomesDrag)
        // The tap was the beginning of this, and not a click.
        hasTapped = false
        isAgain = false
        mode = Mode.DRAGGING
        target.feel(isDrag = true)
        target.touch("down")
    }

    private fun leaveOne() {
        mode = Mode.LEFT_OVER
        hold()
    }

    private fun hold() { heldX = 0f; heldY = 0f }

    /** Passes on a movement, with a share of what was held back. */
    private fun pay(x: Float, y: Float) {
        val share = if (hypot(heldX, heldY) < 0.5f) 1f else SHARE
        val extraX = heldX * share
        val extraY = heldY * share
        heldX -= extraX
        heldY -= extraY
        give(x + extraX, y + extraY)
    }

    private fun payAll() {
        give(heldX, heldY)
        hold()
    }

    private fun give(x: Float, y: Float) {
        if (x == 0f && y == 0f) return
        if (mode == Mode.SCROLLING) target.scroll(x, y) else target.move(x, y)
    }
}
