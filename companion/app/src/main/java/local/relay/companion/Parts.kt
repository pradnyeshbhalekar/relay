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
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.safeDrawingPadding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.ListItem
import androidx.compose.material3.ListItemDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalDensity
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp

/** Text this large needs the full width to itself. */
val isTextLarge @Composable get() = LocalDensity.current.fontScale > 1.3f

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
                    .padding(horizontal = 24.dp, vertical = 12.dp),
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
    Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        // Moved so that the arrow itself lines up with the edge of the page.
        IconButton(onClick = back, Modifier.offset(x = (-12).dp)) {
            Icon(painterResource(R.drawable.ic_back), "Back", tint = colors.onBackground)
        }
        Text(
            title, Modifier.semantics { heading() },
            color = colors.onBackground, style = MaterialTheme.typography.titleLarge)
    }
}

/** A title, and the rows that belong to it on one quiet surface. */
@Composable
fun Group(title: String?, rows: @Composable ColumnScope.() -> Unit) {
    val colors = MaterialTheme.colorScheme
    if (title == null) Spacer(Modifier.height(16.dp)) else {
        Text(
            title, Modifier.padding(start = 16.dp, top = 24.dp, bottom = 8.dp).semantics { heading() },
            color = colors.onBackground, style = MaterialTheme.typography.titleSmall)
    }
    Surface(shape = MaterialTheme.shapes.large, color = colors.surfaceContainer) { Column(content = rows) }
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
    val shownValue: (@Composable () -> Unit)? = value?.let {
        {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (dot != null) Box(Modifier.size(8.dp).background(dot, CircleShape))
                Text(
                    it, color = if (isToDo) colors.primary else colors.onSurfaceVariant,
                    style = MaterialTheme.typography.bodyMedium)
            }
        }
    }
    val isBelow = isTextLarge
    val below: (@Composable () -> Unit)? = if (hint == null && !(isBelow && value != null)) null else {
        {
            Column {
                if (isBelow) shownValue?.invoke()
                if (hint != null) Text(hint)
            }
        }
    }
    val end: (@Composable () -> Unit)? = if ((isBelow || value == null) && !opens) null else {
        {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
                if (!isBelow) shownValue?.invoke()
                if (opens) Icon(
                    painterResource(R.drawable.ic_next), null, Modifier.size(20.dp), tint = colors.onSurfaceVariant)
            }
        }
    }
    ListItem(
        headlineContent = { Text(title) },
        supportingContent = below,
        leadingContent = icon?.let { { Icon(painterResource(it), null, Modifier.size(24.dp), tint = colors.primary) } },
        trailingContent = end,
        colors = ListItemDefaults.colors(containerColor = Color.Transparent),
        modifier = if (onClick == null) Modifier.semantics(mergeDescendants = true) {}
            else Modifier.clickable(role = Role.Button, onClick = onClick),
    )
}

/** The large line in the middle of a screen, and a quieter one below it. */
@Composable
fun Headline(title: String, detail: String?, modifier: Modifier = Modifier) {
    val colors = MaterialTheme.colorScheme
    Column(modifier, horizontalAlignment = Alignment.CenterHorizontally) {
        Text(
            title, Modifier.semantics { heading() }, color = colors.onBackground, textAlign = TextAlign.Center,
            style = MaterialTheme.typography.headlineMedium)
        if (detail != null) {
            Text(
                detail, Modifier.padding(top = 8.dp).widthIn(max = 340.dp), color = colors.onSurfaceVariant,
                textAlign = TextAlign.Center, style = MaterialTheme.typography.bodyLarge)
        }
    }
}

/** The one thing to do on a screen. */
@Composable
fun MainButton(text: String, modifier: Modifier = Modifier, isEnabled: Boolean = true, onClick: () -> Unit) {
    Button(
        onClick = onClick,
        enabled = isEnabled,
        modifier = modifier.heightIn(min = 52.dp),
        colors = ButtonDefaults.buttonColors(containerColor = Brand, contentColor = Color.White),
    ) { Text(text, style = MaterialTheme.typography.titleMedium, textAlign = TextAlign.Center) }
}
