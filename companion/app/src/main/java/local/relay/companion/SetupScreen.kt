package local.relay.companion

import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp

/** One step at a time, until the phone is paired. Steps that are already done never show up. */
@Composable
fun SetupScreen(phone: PhoneState, isPairing: Boolean, actions: Actions) {
    val step = phone.step
    val colors = MaterialTheme.colorScheme
    Page(bottom = {
        Spacer(Modifier.height(32.dp))
        MainButton(if (isPairing) "Pairing…" else step.action, isEnabled = !isPairing) { actions.fix(step) }
        if (step.canSkip) {
            TextButton(onClick = { actions.skip(step) }, Modifier.fillMaxWidth().heightIn(min = 56.dp)) {
                Text("Skip", style = MaterialTheme.typography.titleMedium)
            }
        }
    }) {
        // The text below says the same, so TalkBack skips the bar.
        LinearProgressIndicator(
            progress = { step.ordinal.toFloat() / Step.entries.size },
            Modifier.fillMaxWidth().clearAndSetSemantics {},
        )
        Text(
            "Step ${step.ordinal + 1} of ${Step.entries.size}",
            Modifier.padding(top = 12.dp).semantics { liveRegion = LiveRegionMode.Polite },
            color = colors.onSurfaceVariant,
            style = MaterialTheme.typography.bodyMedium,
        )
        Icon(
            painterResource(step.icon), contentDescription = null,
            Modifier.padding(top = 72.dp).size(48.dp), tint = colors.primary)
        Text(
            step.title,
            Modifier.padding(top = 24.dp).semantics { heading() },
            color = colors.onBackground,
            style = MaterialTheme.typography.headlineMedium,
        )
        Text(
            step.reason,
            Modifier.padding(top = 12.dp),
            color = colors.onSurfaceVariant,
            style = MaterialTheme.typography.bodyLarge,
        )
    }
}
