package local.relay.companion

import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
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
    Column(Modifier.fillMaxWidth().padding(bottom = 24.dp)) {
        PictureCard(Modifier.padding(top = 4.dp), height = 300.dp) {
            Image(painterResource(R.drawable.logo_on_dark), contentDescription = null, Modifier.size(150.dp, 89.dp))
        }
        Headline(
            "Welcome to Relay", "Your phone's calls, texts, notifications and files, on your Mac.",
            Modifier.padding(top = 28.dp))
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
    Column(Modifier.fillMaxWidth().padding(bottom = 24.dp)) {
        StepCount(step)
        IconCard(step.icon)
        Headline(step.title, step.reason, Modifier.padding(top = 28.dp))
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
fun StepCount(step: Step) {
    val colors = MaterialTheme.colorScheme
    Row(
        Modifier.fillMaxWidth().heightIn(min = 52.dp).padding(horizontal = 4.dp), verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Text(
            "Step ${step.ordinal + 1} of ${Step.entries.size}",
            Modifier.weight(1f).semantics { liveRegion = LiveRegionMode.Polite },
            color = colors.onBackground, style = MaterialTheme.typography.titleSmall)
        Step.entries.forEach {
            val color = if (it == step) Moon else colors.onBackground.copy(alpha = if (it < step) 1f else 0.18f)
            Box(Modifier.size(if (it == step) 24.dp else 8.dp, 8.dp).background(color, CircleShape))
        }
    }
}
