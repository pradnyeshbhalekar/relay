package local.relay.companion

import android.content.Context
import android.os.SystemClock
import android.view.HapticFeedbackConstants
import android.view.View
import android.view.WindowInsets as ViewInsets
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.ime
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.systemGestureExclusion
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.derivedStateOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.rotate
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.platform.LocalViewConfiguration
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.onClick
import androidx.compose.ui.semantics.onLongClick
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.lifecycle.compose.LifecycleStartEffect
import kotlinx.coroutines.delay

/** Moves the Mac's pointer and types on it. Only at home. */
@Composable
fun TouchpadScreen(phone: PhoneState, actions: Actions) {
    val touchpad = phone.mac?.touchpad
    val close = { actions.show(Place.CONTROLS) }
    when {
        !phone.isConnected || phone.mac == null ->
            Explain(phone.status, "The touchpad comes back by itself when your Mac is connected.", close)
        phone.isAway -> Explain(
            "Not on the same Wi-Fi", "The touchpad only works while this phone and your Mac are on the same Wi-Fi.", close)
        touchpad == MacInfo.Touchpad.NOT_ALLOWED -> Explain(
            "Your Mac has to allow it",
            "On your Mac, open System Settings, Privacy & Security, Accessibility. Then turn on Relay.", close)
        touchpad == MacInfo.Touchpad.OFF -> Explain(
            "The touchpad is off", "Turn on “Use phone as touchpad” in Relay's settings on your Mac.", close)
        else -> Pad(close)
    }
}

@Composable
private fun Explain(title: String, detail: String, close: () -> Unit) = Page {
    Column(Modifier.padding(bottom = 12.dp)) {
        BackBar("Touchpad", close)
        MacStage(isConnected = false, Modifier.padding(top = 10.dp))
        Headline(title, detail, Modifier.padding(top = 24.dp))
    }
}

/** Passes on what the fingers and keys do, if the Mac can take it. */
private class PadInput(private val view: View, slop: Float) : TouchTarget, KeyTarget {
    private companion object { const val STAY_ON = 120_000L }

    private val queue get() = RelayListener.current?.touchpad
    private var used = 0L
    var keyboard: MacKeyboard? = null
    val gestures = TouchGestures(slop, this)
    /** Whether the screen may stay on without being touched. */
    var isInUse by mutableStateOf(false)
        private set

    fun use() {
        used = SystemClock.uptimeMillis()
        isInUse = true
    }

    /** Returns when it hasn't been used for a while. */
    suspend fun waitUntilUnused() {
        while (true) {
            val left = used + STAY_ON - SystemClock.uptimeMillis()
            if (left <= 0) break
            delay(left)
        }
        isInUse = false
    }

    override fun move(x: Float, y: Float) { queue?.move(x, y) }
    override fun scroll(x: Float, y: Float) { queue?.scroll(x, y) }

    override fun touch(action: String) {
        queue?.touch(action)
        // A click can put the Mac's cursor somewhere else.
        if (action != "up") keyboard?.forget()
    }

    override fun feel(isDrag: Boolean) {
        view.performHapticFeedback(if (isDrag) HapticFeedbackConstants.DRAG_START else HapticFeedbackConstants.CONTEXT_CLICK)
    }

    override fun type(text: String) { use(); queue?.type(text) }
    override fun key(action: String) { use(); queue?.key(action) }

    /** From a button, which has no gesture that it could still become. */
    fun click(action: String) {
        use()
        gestures.settle()
        feel(isDrag = false)
        touch(action)
    }

    fun end() {
        gestures.cancel()
        keyboard?.forget()
        queue?.touch("end")
    }
}

@Composable
private fun Pad(close: () -> Unit) {
    val view = LocalView.current
    val density = LocalDensity.current
    val slop = with(density) { LocalViewConfiguration.current.touchSlop.toDp().value }
    val input = remember(view, slop) { PadInput(view, slop) }
    LifecycleStartEffect(input) {
        input.use()
        onStopOrDispose { input.end() }
    }
    LaunchedEffect(input.isInUse) { if (input.isInUse) input.waitUntilUnused() }
    DisposableEffect(view, input.isInUse) {
        view.keepScreenOn = input.isInUse
        onDispose { view.keepScreenOn = false }
    }

    val ime = WindowInsets.ime
    val isTyping by remember(ime, density) { derivedStateOf { ime.getBottom(density) > 0 } }
    BoxWithConstraints(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background).safeDrawingPadding()) {
        // A phone on its side has little room left above its keyboard.
        val isShort = maxHeight < 260.dp
        // Invisible, but it has to be somewhere for Android to give it the keyboard.
        AndroidView({ MacKeyboard(it, input).also { input.keyboard = it } }, Modifier.size(1.dp).alpha(0f))
        Column(
            Modifier.fillMaxSize().padding(horizontal = 20.dp, vertical = if (isShort) 4.dp else 8.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            if (!isShort) BackBar("Touchpad", close)
            TouchSurface(input, Modifier.weight(1f))
            if (isTyping) Keys(input)
            if (!isShort || !isTyping) Buttons(input, isTyping)
        }
    }
}

@Composable
private fun TouchSurface(input: PadInput, modifier: Modifier) {
    val view = LocalView.current
    val saved = remember { view.context.getSharedPreferences("touchpad", Context.MODE_PRIVATE) }
    var hasHint by remember { mutableStateOf(!saved.getBoolean("used", false)) }
    Surface(
        modifier
            .fillMaxWidth()
            // Android only allows this for a part of the edge.
            .systemGestureExclusion()
            .semantics {
                contentDescription = "Touchpad"
                onClick("Click") { input.click("click"); true }
                onLongClick("Right click") { input.click("rightClick"); true }
            }
            .pointerInput(input) {
                try {
                    awaitPointerEventScope {
                        while (true) {
                            val changes = awaitPointerEvent().changes
                            input.use()
                            // Compose says it this way when Android takes the touch away, for example to go back.
                            if (changes.any { it.previousPressed && !it.pressed && it.isConsumed }) {
                                input.gestures.cancel()
                                continue
                            }
                            fun dp(value: Float) = value / density
                            val moved = changes.filter { it.pressed && it.previousPressed }
                            if (moved.isNotEmpty()) input.gestures.move(
                                moved.associate { it.id.value to (dp(it.position.x) to dp(it.position.y)) },
                                moved[0].uptimeMillis)
                            for (change in changes) {
                                if (change.pressed && !change.previousPressed) {
                                    if (hasHint) { hasHint = false; saved.edit().putBoolean("used", true).apply() }
                                    input.gestures.down(
                                        change.id.value, dp(change.position.x), dp(change.position.y), change.uptimeMillis)
                                }
                                if (!change.pressed && change.previousPressed) {
                                    input.gestures.up(change.id.value, change.uptimeMillis)
                                }
                                change.consume()
                            }
                        }
                    }
                } finally {
                    input.gestures.cancel()
                }
            },
        shape = MaterialTheme.shapes.extraLarge, color = MaterialTheme.colorScheme.surfaceContainer,
    ) {
        if (hasHint) Box(contentAlignment = Alignment.Center) {
            Text(
                "Tap to click, or with two fingers to right-click.\nScroll with two fingers.\n" +
                    "To drag, tap, then hold and move.",
                Modifier.padding(24.dp), color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center, style = MaterialTheme.typography.bodyMedium)
        }
    }
}

@Composable
private fun Buttons(input: PadInput, isTyping: Boolean) = Row(
    Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.CenterVertically,
) {
    PadButton({ input.click("click") }) { ButtonText("Left click") }
    PadButton({ input.click("rightClick") }) { ButtonText("Right click") }
    FilledTonalButton(
        {
            input.use()
            val keyboard = input.keyboard ?: return@FilledTonalButton
            if (isTyping) keyboard.windowInsetsController?.hide(ViewInsets.Type.ime()) else {
                keyboard.requestFocus()
                keyboard.windowInsetsController?.show(ViewInsets.Type.ime())
            }
        },
        Modifier.heightIn(min = 54.dp), contentPadding = PaddingValues(horizontal = 20.dp),
        colors = ButtonDefaults.filledTonalButtonColors(
            MaterialTheme.colorScheme.onBackground, MaterialTheme.colorScheme.background),
    ) {
        Icon(
            painterResource(R.drawable.ic_keyboard), if (isTyping) "Hide keyboard" else "Show keyboard", Modifier.size(24.dp))
    }
}

/** The keys that a phone's keyboard doesn't have. */
@Composable
private fun Keys(input: PadInput) = Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(6.dp)) {
    fun press(name: String) {
        input.gestures.settle()
        input.feel(isDrag = false)
        input.keyboard?.press(name)
    }
    PadButton({ press("escape") }) { KeyText("Esc") }
    PadButton({ press("tab") }) { KeyText("Tab") }
    for ((name, label, turn) in listOf(
        Triple("left", "Left", 0f), Triple("up", "Up", 90f), Triple("down", "Down", 270f), Triple("right", "Right", 180f))) {
        PadButton({ press(name) }) {
            Icon(painterResource(R.drawable.ic_back), label, Modifier.size(20.dp).rotate(turn))
        }
    }
}

@Composable
private fun RowScope.PadButton(onClick: () -> Unit, content: @Composable RowScope.() -> Unit) = FilledTonalButton(
    onClick, Modifier.weight(1f).heightIn(min = 54.dp), contentPadding = PaddingValues(horizontal = 4.dp), content = content)

@Composable
private fun ButtonText(text: String) =
    Text(text, style = MaterialTheme.typography.labelLarge, textAlign = TextAlign.Center)

/** Stays on one line, however large the text is. */
@Composable
private fun KeyText(text: String) = Text(
    text, maxLines = 1, softWrap = false, overflow = TextOverflow.Visible,
    style = MaterialTheme.typography.run { if (isTextLarge) labelMedium else labelLarge })
