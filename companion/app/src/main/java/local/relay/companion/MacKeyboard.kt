package local.relay.companion

import android.content.Context
import android.icu.text.BreakIterator
import android.text.Editable
import android.text.InputType
import android.text.Selection
import android.text.SpannableStringBuilder
import android.view.KeyEvent
import android.view.View
import android.view.inputmethod.BaseInputConnection
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputConnection
import android.view.inputmethod.InputMethodManager

/** Where typed text goes. */
interface KeyTarget {
    fun type(text: String)
    fun key(action: String)
}

/**
 * Lets this phone's keyboard type on the Mac. Android's keyboards change what they already gave, such as a word that
 * you're still swiping, so this keeps the last few words in memory, and tells the Mac how to get from what it has to what
 * it should be. Nothing is shown, saved or offered to other apps, and keyboards are asked not to learn from it.
 */
class MacKeyboard(context: Context, private val target: KeyTarget) : View(context) {
    private companion object { const val KEEP = 500 }

    private val manager = context.getSystemService(InputMethodManager::class.java)
    private var typing: Typing? = null

    init {
        isFocusable = true
        isFocusableInTouchMode = true
        defaultFocusHighlightEnabled = false
        importantForAccessibility = IMPORTANT_FOR_ACCESSIBILITY_NO
        importantForAutofill = IMPORTANT_FOR_AUTOFILL_NO_EXCLUDE_DESCENDANTS
        importantForContentCapture = IMPORTANT_FOR_CONTENT_CAPTURE_NO_EXCLUDE_DESCENDANTS
    }

    override fun onCheckIsTextEditor() = true

    override fun onCreateInputConnection(info: EditorInfo): InputConnection {
        // Several lines, because that gives a normal Return key.
        info.inputType = InputType.TYPE_CLASS_TEXT or InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS or
            InputType.TYPE_TEXT_FLAG_MULTI_LINE
        info.imeOptions = EditorInfo.IME_ACTION_NONE or EditorInfo.IME_FLAG_NO_PERSONALIZED_LEARNING or
            EditorInfo.IME_FLAG_NO_FULLSCREEN or EditorInfo.IME_FLAG_NO_EXTRACT_UI
        info.initialSelStart = 0
        info.initialSelEnd = 0
        return Typing().also { typing = it }
    }

    /** The Mac's own cursor is somewhere else now, so what was typed before can't be changed any more. */
    fun forget() {
        val old = typing ?: return
        if (old.isEmpty) return
        typing = null
        old.close()
        manager.restartInput(this)
    }

    /** For a keyboard with real keys, and for some keys of the others. */
    override fun onKeyDown(code: Int, event: KeyEvent) = press(event) || super.onKeyDown(code, event)

    private fun press(event: KeyEvent): Boolean {
        if (event.action != KeyEvent.ACTION_DOWN) return false
        val name = when (event.keyCode) {
            KeyEvent.KEYCODE_DEL -> { typing.let { if (it == null || !it.deleteLast()) target.key("delete") }; return true }
            KeyEvent.KEYCODE_ENTER, KeyEvent.KEYCODE_NUMPAD_ENTER -> { write("\n"); return true }
            KeyEvent.KEYCODE_ESCAPE -> "escape"
            KeyEvent.KEYCODE_TAB -> "tab"
            KeyEvent.KEYCODE_DPAD_LEFT -> "left"
            KeyEvent.KEYCODE_DPAD_RIGHT -> "right"
            KeyEvent.KEYCODE_DPAD_UP -> "up"
            KeyEvent.KEYCODE_DPAD_DOWN -> "down"
            else -> null
        }
        if (name != null) {
            press(name)
            return true
        }
        val character = event.unicodeChar
        // Shortcuts and accents that wait for a letter aren't text.
        if (character <= 0 || event.isCtrlPressed || event.isMetaPressed) return false
        write(String(Character.toChars(character)))
        return true
    }

    private fun write(text: String) {
        val typing = typing
        when {
            typing != null -> { typing.finish(); typing.commitText(text, 1) }
            text == "\n" -> target.key("return")
            else -> target.type(text)
        }
    }

    /** One of the keys that a phone's keyboard doesn't have. */
    fun press(name: String) {
        typing?.finish()
        target.key(name)
        forget()
    }

    private inner class Typing : BaseInputConnection(this, true) {
        private val text = SpannableStringBuilder()
        /** What the Mac has of it. */
        private var sent = ""
        private var depth = 0
        private var isClosed = false

        val isEmpty get() = text.isEmpty() && sent.isEmpty()

        override fun getEditable(): Editable = text

        fun close() {
            isClosed = true
            text.clear()
            sent = ""
        }

        /** Makes sure the Mac has everything, before a key that isn't text. */
        fun finish() { if (!isClosed) { removeComposingSpans(text); depth = 0; update() } }

        fun deleteLast(): Boolean {
            if (isClosed || text.isEmpty()) return false
            change {
                removeComposingSpans(text)
                val end = Selection.getSelectionEnd(text).let { if (it < 0) text.length else it }
                val start = Selection.getSelectionStart(text).let { if (it < 0) end else it }
                if (start != end) text.delete(minOf(start, end), maxOf(start, end))
                else if (end > 0) text.delete(Backspace.start(text.toString(), end), end)
            }
            return true
        }

        private fun change(action: () -> Unit): Boolean {
            if (isClosed) return false
            depth++
            try { action() } finally { depth = maxOf(0, depth - 1) }
            if (depth == 0) update()
            return true
        }

        override fun beginBatchEdit(): Boolean { depth++; return !isClosed }

        override fun endBatchEdit(): Boolean {
            if (depth > 0 && --depth == 0 && !isClosed) update()
            return depth > 0
        }

        override fun commitText(new: CharSequence, cursor: Int) = change { super.commitText(new.toString(), cursor) }
        override fun setComposingText(new: CharSequence, cursor: Int) = change { super.setComposingText(new.toString(), cursor) }
        override fun setComposingRegion(start: Int, end: Int) = change { super.setComposingRegion(start, end) }
        override fun finishComposingText() = change { super.finishComposingText() }
        override fun setSelection(start: Int, end: Int) = change { super.setSelection(start, end) }

        override fun deleteSurroundingText(before: Int, after: Int) =
            change { deleteBeyond(before); super.deleteSurroundingText(before, after) }

        override fun deleteSurroundingTextInCodePoints(before: Int, after: Int) =
            change { deleteBeyond(before); super.deleteSurroundingTextInCodePoints(before, after) }

        /** There's more on the Mac than what was typed here. A keyboard can't know how much, so it's one at a time. */
        private fun deleteBeyond(before: Int) { if (before > 0 && text.isEmpty() && sent.isEmpty()) target.key("delete") }

        override fun sendKeyEvent(event: KeyEvent): Boolean {
            if (isClosed) return false
            return press(event) || event.action == KeyEvent.ACTION_UP
        }

        override fun performEditorAction(action: Int): Boolean {
            if (isClosed) return false
            write("\n")
            return true
        }

        private fun update() {
            val now = text.toString()
            if (now != sent) {
                val same = Backspace.common(sent, now)
                repeat(Backspace.count(sent, same)) { target.key("delete") }
                give(now.substring(same))
                sent = now
            }
            val isComposing = getComposingSpanStart(text) >= 0
            // A long text needn't be remembered. Between two words is a good moment.
            if (now.length > KEEP && !isComposing && now.last().isWhitespace()) return forget()
            manager.updateSelection(
                this@MacKeyboard, Selection.getSelectionStart(text), Selection.getSelectionEnd(text),
                getComposingSpanStart(text), getComposingSpanEnd(text))
        }

        private fun give(new: String) {
            new.split('\n').forEachIndexed { index, line ->
                if (index > 0) target.key("return")
                if (line.isNotEmpty()) target.type(line)
            }
        }
    }
}

/**
 * What one press of Delete removes on a Mac, which was measured there. It's a whole character, such as an emoji or a
 * letter with its accent. But in Hindi, Arabic, Thai and others it's only the last sign.
 */
object Backspace {
    /** Where the last character before [end] begins. */
    fun start(text: String, end: Int): Int {
        if (end <= 0) return 0
        val last = text.codePointBefore(end)
        val before = end - Character.charCount(last)
        if (isBySign(last)) return before
        // Invisible joiners go together with the sign before them.
        if ((last == 0x200C || last == 0x200D) && before > 0 && isBySign(text.codePointBefore(before))) return before - 1
        val characters = BreakIterator.getCharacterInstance()
        characters.setText(text)
        return characters.preceding(end).coerceAtLeast(0)
    }

    private fun isBySign(character: Int) = character in 0x0590..0x1AFF && character !in 0x1100..0x11FF ||
        character in 0xA800..0xABFF && character !in 0xA960..0xA97F

    fun count(text: String, from: Int): Int {
        var end = text.length
        var count = 0
        while (end > from) { end = start(text, end); count++ }
        return count
    }

    /** How much of [old] can stay, without ending in the middle of something that Delete removes as a whole. */
    fun common(old: String, new: String): Int {
        val same = old.commonPrefixWith(new).length
        var end = old.length
        while (end > same) end = start(old, end)
        return end
    }
}
