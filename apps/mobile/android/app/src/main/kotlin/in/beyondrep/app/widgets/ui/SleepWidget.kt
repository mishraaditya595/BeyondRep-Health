package `in`.beyondrep.app.widgets.ui

import `in`.beyondrep.app.widgets.Content
import `in`.beyondrep.app.widgets.MetricColour
import `in`.beyondrep.app.widgets.SleepBar
import `in`.beyondrep.app.widgets.SleepBody
import `in`.beyondrep.app.widgets.TextRes
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceModifier
import androidx.glance.layout.Alignment
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.width
import `in`.beyondrep.app.widgets.Text as Phrase

/** Sleep (small, medium): time asleep and score; medium adds deep, REM and core bars. */
@Composable
fun SleepLayout(content: Content<SleepBody>, ui: WidgetUi) {
    val wide = isWide()
    ContentCard(content, ui, { it.contentDescription }) { s ->
        Row(modifier = GlanceModifier.fillMaxWidth()) {
            Column(modifier = GlanceModifier.defaultWeight()) {
                SleepSummary(s, ui)
            }
            if (wide && s.message == null) {
                Spacer(GlanceModifier.width(12.dp))
                Column(modifier = GlanceModifier.defaultWeight()) {
                    val longest = s.bars.mapNotNull { it.minutes }.maxOrNull() ?: 0
                    s.bars.forEach { SleepStage(it, longest, s.colour, ui) }
                }
            }
        }
    }
}

@Composable
private fun SleepSummary(s: SleepBody, ui: WidgetUi) {
    Label(ui.text(Phrase(TextRes.LABEL_SLEEP)))
    val message = s.message
    if (message != null) {
        StateMessage(ui.text(message))
    } else {
        MetricValue(s.asleep, s.colour, 28.sp)
        Secondary(ui.text(Phrase(TextRes.LABEL_SLEEP_SCORE)) + " " + s.score)
        if (!ui.largeText) s.note?.let { Secondary(ui.text(it)) }
    }
}

@Composable
private fun SleepStage(bar: SleepBar, longest: Int, colour: MetricColour, ui: WidgetUi) {
    Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Secondary(ui.text(bar.label), 11.sp)
        Spacer(GlanceModifier.defaultWeight())
        LoadBar(if (longest > 0) (bar.minutes ?: 0) / longest.toFloat() else 0f, colour, width = 40)
        Spacer(GlanceModifier.width(6.dp))
        Secondary(bar.value, 11.sp)
    }
}
