package local.relay.companion

import androidx.compose.foundation.Image
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.painterResource
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp

/** The first thing you see after installing. */
@Composable
fun WelcomeScreen(start: () -> Unit) = Page {
    Spacer(Modifier.height(24.dp))
    Column(Modifier.fillMaxWidth().padding(vertical = 24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Image(painterResource(R.drawable.logo), contentDescription = null, Modifier.size(147.dp, 87.dp))
        Headline(
            "Welcome to Relay", "Your phone's calls, texts, notifications and files, on your Mac.",
            Modifier.padding(top = 32.dp))
    }
    Column(Modifier.fillMaxWidth()) {
        MainButton("Get started", Modifier.fillMaxWidth(), onClick = start)
        Spacer(Modifier.height(56.dp))
    }
}

/** One permission at a time. Those that are already on never show up. [PairScreen] comes after them. */
@Composable
fun SetupScreen(phone: PhoneState, actions: Actions) = Page {
    val step = phone.step
    val colors = MaterialTheme.colorScheme
    StepCount(step)
    Column(Modifier.fillMaxWidth().padding(vertical = 24.dp), horizontalAlignment = Alignment.CenterHorizontally) {
        Icon(painterResource(step.icon), contentDescription = null, Modifier.size(56.dp), tint = Brand)
        Headline(step.title, step.reason, Modifier.padding(top = 24.dp))
    }
    Column(Modifier.fillMaxWidth()) {
        MainButton(step.action, Modifier.fillMaxWidth()) { actions.fix(step) }
        // The same room without it, so that the button above stays where it is from one step to the next.
        if (step.canSkip) {
            TextButton(onClick = { actions.skip(step) }, Modifier.fillMaxWidth().padding(top = 4.dp).heightIn(min = 52.dp)) {
                Text("Skip", color = colors.onSurfaceVariant, style = MaterialTheme.typography.titleMedium)
            }
        } else {
            Spacer(Modifier.height(56.dp))
        }
    }
}

@Composable
fun StepCount(step: Step) = Text(
    "Step ${step.ordinal + 1} of ${Step.entries.size}",
    Modifier.padding(top = 12.dp).semantics { liveRegion = LiveRegionMode.Polite },
    color = MaterialTheme.colorScheme.onSurfaceVariant, style = MaterialTheme.typography.bodyMedium)
