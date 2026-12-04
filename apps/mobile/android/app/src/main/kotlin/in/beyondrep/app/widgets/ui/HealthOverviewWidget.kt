package `in`.beyondrep.app.widgets.ui

import `in`.beyondrep.app.widgets.Content
import `in`.beyondrep.app.widgets.Stat
import `in`.beyondrep.app.widgets.StatsBody
import `in`.beyondrep.app.widgets.TextRes
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceModifier
import androidx.glance.layout.Column
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height

/**
 * Health overview (large): energy, sleep, resting HR, HRV, steps, active kcal and weight in a
 * two-column grid. One "As of" line for the whole grid when values are stale.
 */
@Composable
fun HealthOverviewLayout(content: Content<StatsBody>, ui: WidgetUi) {
    ContentCard(content, ui, { it.contentDescription }) { body ->
        val shared = sharedMessage(body)
        if (shared != null) {
            StateMessage(ui.text(shared))
        } else {
            body.stats.chunked(2).forEach { pair ->
                Row(modifier = GlanceModifier.fillMaxWidth()) {
                    pair.forEach { stat ->
                        Column(modifier = GlanceModifier.defaultWeight()) { GridStat(stat, ui) }
                    }
                    if (pair.size == 1) Spacer(GlanceModifier.defaultWeight())
                }
                Spacer(GlanceModifier.height(4.dp))
            }
            if (!ui.largeText) {
                body.stats.firstNotNullOfOrNull { s -> s.note?.takeIf { it.res == TextRes.AS_OF } }
                    ?.let { Secondary(ui.text(it)) }
            }
        }
    }
}

@Composable
private fun GridStat(stat: Stat, ui: WidgetUi) {
    Secondary(ui.text(stat.label))
    val message = stat.message
    if (message != null) {
        Secondary(ui.text(message))
    } else {
        MetricValue(stat.value, stat.colour, 20.sp, stat.unit?.let { ui.text(it) })
    }
    // Energy learning ("5 days to learn") is the one non-"As of" note.
    if (!ui.largeText) stat.note?.takeIf { it.res != TextRes.AS_OF }?.let { Secondary(ui.text(it), 11.sp) }
}
