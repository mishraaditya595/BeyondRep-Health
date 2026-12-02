package `in`.beyondrep.wear.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.size
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.wear.compose.foundation.lazy.ScalingLazyColumn
import `in`.beyondrep.wear.core.glance.DetailModel
import `in`.beyondrep.wear.core.glance.GlanceState
import `in`.beyondrep.wear.core.glance.Metric
import `in`.beyondrep.wear.core.glance.SleepStages
import `in`.beyondrep.wear.core.look.MetricColor
import `in`.beyondrep.wear.core.look.SleepStageShade

/** Time asleep, the phone's score, the stages and the last seven nights. */
@Composable
fun SleepDetailScreen(detail: DetailModel) {
    ScalingLazyColumn(
        modifier = Modifier.fillMaxSize(),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        item { BrTitle("Sleep") }
        item { MetricValue(detail.value, null, MetricColor.SLEEP, MetricSize.LARGE) }
        detail.caption?.let { item { BrText(it, color = Palette.sleep, size = 11) } }
        detail.stages?.let { item { StagesBar(it) } }
        item { BrText("Last 7 nights", color = Palette.secondary, size = 11) }
        item { WeekChart(detail, Metric.SLEEP, ChartStyle.BARS) }
        detail.weekAverage?.let { item { BrText("7-night average ${GlanceState.sleepText(it)}", color = Palette.secondary, size = 11) } }
    }
}

@Composable
private fun StagesBar(stages: SleepStages) {
    val parts: List<Triple<String, Int, Color>> = listOf(
        Triple("Deep", stages.deep, Palette.stage(SleepStageShade.DEEP)),
        Triple("Core", stages.core, Palette.stage(SleepStageShade.CORE)),
        Triple("REM", stages.rem, Palette.stage(SleepStageShade.REM)),
        Triple("Awake", stages.awake, Palette.stage(SleepStageShade.AWAKE)),
    )
    val spoken = "Sleep stages: " + parts.joinToString(", ") { "${it.first} ${GlanceState.sleepText(it.second)}" }
    Column(
        Modifier.fillMaxWidth(0.85f).semantics(mergeDescendants = true) { contentDescription = spoken },
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Canvas(Modifier.fillMaxWidth().height(10.dp)) {
            val total = parts.sumOf { it.second }.coerceAtLeast(1).toFloat()
            val gap = 2.dp.toPx()
            val available = size.width - gap * (parts.size - 1)
            var x = 0f
            for ((_, minutes, color) in parts) {
                val width = (available * minutes / total).coerceAtLeast(2f)
                drawRoundRect(color, Offset(x, 0f), Size(width, size.height), CornerRadius(3.dp.toPx()))
                x += width + gap
            }
        }
        for (row in parts.chunked(2)) {
            Row(Modifier.fillMaxWidth()) {
                for ((name, minutes, color) in row) {
                    Row(Modifier.weight(1f), horizontalArrangement = Arrangement.spacedBy(4.dp), verticalAlignment = Alignment.CenterVertically) {
                        Canvas(Modifier.size(6.dp)) { drawCircle(color) }
                        BrText("$name ${GlanceState.sleepText(minutes)}", color = Palette.secondary, size = 10, maxLines = 1)
                    }
                }
            }
        }
    }
}
