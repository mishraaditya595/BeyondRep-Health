package `in`.beyondrep.wear.ui.workout

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import `in`.beyondrep.wear.core.look.StatLine
import `in`.beyondrep.wear.core.look.WatchLook
import `in`.beyondrep.wear.core.session.WorkoutSummary
import `in`.beyondrep.wear.ui.BrButton
import `in`.beyondrep.wear.ui.BrText
import `in`.beyondrep.wear.ui.BrTitle
import `in`.beyondrep.wear.ui.MetricSize
import `in`.beyondrep.wear.ui.MetricValue
import `in`.beyondrep.wear.ui.Palette

/** After Save. The heart rate row appears only when a heart rate was measured; the status line says what the phone has. */
@Composable
fun SummaryScreen(summary: WorkoutSummary, status: String, onDone: () -> Unit) {
    ScalingLazyColumn(
        modifier = Modifier.fillMaxSize(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        item { BrTitle("Done") }
        item {
            BrText(
                summary.name, size = 13, weight = FontWeight.SemiBold, align = TextAlign.Center,
                modifier = Modifier.fillMaxWidth(0.85f),
            )
        }
        for (line in WatchLook.summaryLines(summary)) item { Stat(line) }
        item {
            BrText(
                status, color = Palette.secondary, size = 11, align = TextAlign.Center,
                modifier = Modifier.fillMaxWidth(0.85f),
            )
        }
        item { BrButton("Done", onDone, Modifier.fillMaxWidth(0.85f), prominent = true) }
    }
}

@Composable
private fun Stat(line: StatLine) {
    Row(
        Modifier.fillMaxWidth(0.8f).clearAndSetSemantics { contentDescription = line.spoken },
        horizontalArrangement = Arrangement.SpaceBetween,
        verticalAlignment = Alignment.Bottom,
    ) {
        BrText(line.label, size = 11, modifier = Modifier.weight(1f))
        MetricValue(line.value, line.unit, line.color, MetricSize.SMALL)
    }
}
