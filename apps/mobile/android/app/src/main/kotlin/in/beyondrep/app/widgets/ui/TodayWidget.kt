package `in`.beyondrep.app.widgets.ui

import `in`.beyondrep.app.widgets.Content
import `in`.beyondrep.app.widgets.EnergyBody
import `in`.beyondrep.app.widgets.NextWorkoutBody
import `in`.beyondrep.app.widgets.Stat
import `in`.beyondrep.app.widgets.TextRes
import `in`.beyondrep.app.widgets.TodayBody
import `in`.beyondrep.app.widgets.WeekBody
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceModifier
import androidx.glance.action.clickable
import androidx.glance.layout.Alignment
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.width
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import `in`.beyondrep.app.widgets.Text as Phrase

/**
 * Today (medium, large): the session or next workout (its own tap target), energy, last night's
 * sleep and the week. Large adds steps and resting HR. The rest of the card opens Today.
 */
@Composable
fun TodayLayout(content: Content<TodayBody>, ui: WidgetUi) {
    val tall = isTall()
    ContentCard(content, ui, { it.contentDescription }) { t ->
        if (tall) TodayLarge(t, ui) else TodayMedium(t, ui)
    }
}

@Composable
private fun TodayMedium(t: TodayBody, ui: WidgetUi) {
    Row(modifier = GlanceModifier.fillMaxWidth()) {
        Column(modifier = GlanceModifier.defaultWeight()) {
            Session(t.session, ui, wide = false)
            WeekSummary(t.week, ui)
        }
        Spacer(GlanceModifier.width(12.dp))
        Column(modifier = GlanceModifier.defaultWeight()) {
            HealthLines(t.energy, t.sleep, ui)
            t.week.dots?.let {
                Spacer(GlanceModifier.height(4.dp))
                WeekDots(it, t.week.colour)
            }
        }
    }
}

@Composable
private fun TodayLarge(t: TodayBody, ui: WidgetUi) {
    Session(t.session, ui, wide = true)
    Spacer(GlanceModifier.height(12.dp))
    val message = t.energy.message
    if (message != null) {
        StateMessage(ui.text(message))
    } else {
        Row(modifier = GlanceModifier.fillMaxWidth()) {
            Column(modifier = GlanceModifier.defaultWeight()) {
                Label(ui.text(Phrase(TextRes.LABEL_ENERGY)))
                EnergyBlock(t.energy, ui)
            }
            Column(modifier = GlanceModifier.defaultWeight()) { StatBlock(t.sleep, ui, 24.sp) }
        }
        Spacer(GlanceModifier.height(8.dp))
        Row(modifier = GlanceModifier.fillMaxWidth()) {
            t.extras.forEach { stat ->
                Column(modifier = GlanceModifier.defaultWeight()) { StatBlock(stat, ui, 20.sp) }
            }
        }
    }
    Spacer(GlanceModifier.height(8.dp))
    t.week.dots?.let { WeekDots(it, t.week.colour) }
    WeekSummary(t.week, ui)
}

/** The session part opens the workout itself (Resume or next workout), not Today. */
@Composable
private fun Session(s: NextWorkoutBody, ui: WidgetUi, wide: Boolean) {
    val description = ui.describe(s.contentDescription)
    Column(
        modifier = GlanceModifier
            .fillMaxWidth()
            .clickable(ui.open(s.link))
            .semantics { contentDescription = description },
    ) {
        SessionBlock(s, ui, wide)
    }
}

/** Energy score with its band, then sleep, on two lines; one message when health is not connected. */
@Composable
private fun HealthLines(e: EnergyBody, sleep: Stat, ui: WidgetUi) {
    val message = e.message
    if (message != null) {
        StateMessage(ui.text(message))
        return
    }
    Row(verticalAlignment = Alignment.Bottom) {
        MetricValue(e.score, e.colour, 26.sp)
        Spacer(GlanceModifier.width(6.dp))
        e.bandText?.let { Tag(ui.text(it), e.tagColour) }
    }
    e.learning?.let { Secondary(ui.text(it)) }
    Secondary(ui.labelled(sleep.label, sleep.value))
    if (!ui.largeText) e.staleNote?.let { Secondary(ui.text(it)) }
}

@Composable
private fun WeekSummary(w: WeekBody, ui: WidgetUi) {
    Secondary(ui.text(w.summary))
}
