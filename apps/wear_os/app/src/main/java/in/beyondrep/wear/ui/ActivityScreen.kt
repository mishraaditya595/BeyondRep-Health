package `in`.beyondrep.wear.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import `in`.beyondrep.wear.core.activity.ActivityKind
import `in`.beyondrep.wear.core.activity.ActivityPhase
import `in`.beyondrep.wear.core.store.ActivityRow
import java.util.Locale

@Composable
fun ActivityPicker(start: (ActivityKind, Boolean) -> Unit, back: () -> Unit) {
    ScalingLazyColumn(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)) {
        item { BrTitle("Start activity") }
        for (kind in ActivityKind.entries) {
            for (indoor in listOf(true, false)) {
                if (kind == ActivityKind.HIKE && indoor) continue
                val label = (if (indoor) "Indoor " else "Outdoor ") + kind.wireValue
                item { BrButton(label, { start(kind, indoor) }, Modifier.fillMaxWidth(0.88f)) }
            }
        }
        item { BrButton("Back", back, Modifier.fillMaxWidth(0.88f)) }
    }
}

@Composable
fun ActivityRecordingScreen(row: ActivityRow, nowMillis: Long, command: (String) -> Unit, dismiss: () -> Unit) {
    val session = row.session
    val ended = session.phase == ActivityPhase.COMPLETED
    val paused = session.phase == ActivityPhase.PAUSED
    var confirm by remember(row.id) { mutableStateOf<String?>(null) }
    val seconds = session.unpausedMillis(nowMillis) / 1000
    ScalingLazyColumn(Modifier.fillMaxSize(), horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp)) {
        item { BrTitle(if (ended) "Saved on watch" else row.name) }
        item { BrText(String.format(Locale.ROOT, "%d:%02d", seconds / 60, seconds % 60), size = 24) }
        item {
            BrText(session.distanceMeters?.let { String.format(Locale.getDefault(), "%.2f km", it / 1000.0) }
                ?: "Distance unavailable", align = TextAlign.Center)
        }
        if (ended) {
            item { BrButton("Done", dismiss, Modifier.fillMaxWidth(0.88f), prominent = true) }
        } else if (confirm != null) {
            item { BrText(if (confirm == "finish") "Save this activity?" else "Discard this activity?", align = TextAlign.Center) }
            item { BrButton("Confirm", { val action = confirm; confirm = null; action?.let(command) }, Modifier.fillMaxWidth(0.88f)) }
            item { BrButton("Cancel", { confirm = null }, Modifier.fillMaxWidth(0.88f)) }
        } else {
            item { BrButton(if (paused) "Resume" else "Pause", { command(if (paused) "resume" else "pause") }, Modifier.fillMaxWidth(0.88f), prominent = true) }
            item { BrButton("Finish", { confirm = "finish" }, Modifier.fillMaxWidth(0.88f)) }
            item { BrButton("Discard", { confirm = "discard" }, Modifier.fillMaxWidth(0.88f), destructive = true) }
        }
    }
}
