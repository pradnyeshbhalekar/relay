package local.relay.companion

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.FilledIconButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalConfiguration
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp

/** Text this large needs the full width to itself. */
val isTextLarge @Composable get() = LocalDensity.current.fontScale > 1.3f

/** Whether pictures have to leave room for what matters more. */
val isCramped @Composable get() = isTextLarge || LocalConfiguration.current.screenHeightDp < 700

/**
 * A screen that is at least as tall as the phone and scrolls when it needs more, so that large text
 * can't push anything out of reach. Its parts share the room that's left: with three of them, the first is at
 * the top, the second in the middle and the third at the bottom.
 */
@Composable
fun Page(parts: @Composable ColumnScope.() -> Unit) {
    BoxWithConstraints(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) {
        val height = maxHeight
        Column(Modifier.fillMaxSize().verticalScroll(rememberScrollState()), horizontalAlignment = Alignment.CenterHorizontally) {
            Column(
                Modifier
                    .heightIn(min = height)
                    .safeDrawingPadding()
                    .widthIn(max = 520.dp)
                    .fillMaxWidth()
                    .padding(horizontal = 20.dp, vertical = 8.dp),
                verticalArrangement = Arrangement.SpaceBetween,
                horizontalAlignment = Alignment.CenterHorizontally,
                content = parts,
            )
        }
    }
}

/** The top of a page that was opened from another one. */
@Composable
fun BackBar(title: String, back: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    Row(
        Modifier.fillMaxWidth().heightIn(min = 56.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        FilledIconButton(
            back, Modifier.size(48.dp),
            colors = IconButtonDefaults.filledIconButtonColors(colors.surfaceContainer, colors.onSurface),
        ) { Icon(painterResource(R.drawable.ic_back), "Back") }
        Text(
            title, Modifier.semantics { heading() },
            color = colors.onBackground, style = MaterialTheme.typography.headlineSmall)
    }
}

/** A title, and the rows that belong to it on one card. */
@Composable
fun Group(title: String?, rows: @Composable ColumnScope.() -> Unit) {
    val colors = MaterialTheme.colorScheme
    if (title == null) Spacer(Modifier.height(12.dp)) else {
        Text(
            title, Modifier.padding(start = 4.dp, top = 24.dp, bottom = 10.dp).semantics { heading() },
            color = colors.onBackground, style = MaterialTheme.typography.titleLarge)
    }
    Surface(shape = MaterialTheme.shapes.large, color = colors.surfaceContainer) {
        Column(Modifier.padding(vertical = 6.dp), content = rows)
    }
}

/** An icon on a round spot. */
@Composable
fun Spot(
    icon: Int, modifier: Modifier = Modifier, color: Color = MaterialTheme.colorScheme.surfaceContainerHighest,
    tint: Color = MaterialTheme.colorScheme.onSurface, size: Dp = 42.dp,
) = Box(modifier.size(size).background(color, CircleShape), Alignment.Center) {
    Icon(painterResource(icon), contentDescription = null, Modifier.size(22.dp), tint = tint)
}

@Composable
fun Line() = HorizontalDivider(Modifier.padding(horizontal = 16.dp))

/** A row that can only be tapped if there's something to do. [opens] is for the ones that lead to another page. */
@Composable
fun Item(
    title: String, value: String?, hint: String? = null, icon: Int? = null, dot: Color? = null, isToDo: Boolean = false,
    opens: Boolean = false, onClick: (() -> Unit)? = null,
) {
    val colors = MaterialTheme.colorScheme
    val isBelow = isTextLarge
    Row(
        Modifier.fillMaxWidth()
            .then(
                if (onClick == null) Modifier.semantics(mergeDescendants = true) {}
                else Modifier.clickable(role = Role.Button, onClick = onClick))
            .heightIn(min = 60.dp).padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        if (icon != null) { if (isToDo) Spot(icon, color = Moon, tint = Night) else Spot(icon) }
        Column(Modifier.weight(1f)) {
            Text(title, color = colors.onSurface, style = MaterialTheme.typography.titleSmall)
            if (isBelow && value != null) Value(value, dot, isToDo)
            if (hint != null) Text(hint, color = colors.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
        }
        if (!isBelow && value != null) Value(value, dot, isToDo)
        if (opens) Icon(painterResource(R.drawable.ic_next), null, Modifier.size(22.dp), tint = colors.onSurfaceVariant)
    }
}

/** Looks like a button when there's something to do. */
@Composable
private fun Value(text: String, dot: Color?, isToDo: Boolean) {
    val colors = MaterialTheme.colorScheme
    Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        if (dot != null) Box(Modifier.size(8.dp).background(dot, CircleShape))
        if (!isToDo) Text(text, color = colors.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
        else Text(
            text,
            Modifier.padding(vertical = 4.dp).background(colors.onSurface, CircleShape)
                .padding(horizontal = 12.dp, vertical = 6.dp),
            color = colors.surface, style = MaterialTheme.typography.labelMedium)
    }
}

/** The large line of a screen, and a quieter one below it. */
@Composable
fun Headline(title: String, detail: String?, modifier: Modifier = Modifier) {
    val colors = MaterialTheme.colorScheme
    Column(modifier.fillMaxWidth().padding(horizontal = 4.dp)) {
        Text(
            title, Modifier.semantics { heading() }, color = colors.onBackground,
            style = MaterialTheme.typography.headlineMedium)
        if (detail != null) {
            Text(
                detail, Modifier.padding(top = 10.dp), color = colors.onSurfaceVariant,
                style = MaterialTheme.typography.bodyLarge)
        }
    }
}

/** The one thing to do on a screen. */
@Composable
fun MainButton(
    text: String, modifier: Modifier = Modifier, isEnabled: Boolean = true, isOnHero: Boolean = false, onClick: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    Button(
        onClick = onClick,
        enabled = isEnabled,
        modifier = modifier.heightIn(min = 58.dp),
        colors = if (isOnHero) ButtonDefaults.buttonColors(Cream, Night)
            else ButtonDefaults.buttonColors(colors.onBackground, colors.background),
    ) { Text(text, style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center) }
}

/** A question, or only a message if there's nothing to [dismiss]. */
@Composable
fun Ask(title: String?, text: String, confirm: String, dismiss: String?, close: () -> Unit, onConfirm: () -> Unit) {
    val colors = MaterialTheme.colorScheme
    AlertDialog(
        onDismissRequest = close,
        title = title?.let { { Text(it, style = MaterialTheme.typography.headlineSmall) } },
        text = {
            Text(
                text, color = if (title == null) colors.onSurface else colors.onSurfaceVariant,
                style = MaterialTheme.typography.bodyLarge)
        },
        dismissButton = dismiss?.let {
            { TextButton(close, Modifier.heightIn(min = 48.dp)) { Text(it, color = colors.onSurface) } }
        },
        confirmButton = {
            Button(
                onConfirm, Modifier.heightIn(min = 48.dp),
                colors = ButtonDefaults.buttonColors(colors.onSurface, colors.surface),
            ) { Text(confirm) }
        },
        shape = MaterialTheme.shapes.extraLarge,
    )
}
