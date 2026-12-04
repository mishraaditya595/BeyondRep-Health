package `in`.beyondrep.app.widgets.ui

import `in`.beyondrep.app.widgets.Content
import `in`.beyondrep.app.widgets.MetricColour
import `in`.beyondrep.app.widgets.RecoveryBody
import `in`.beyondrep.app.widgets.RecoveryRow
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
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import `in`.beyondrep.app.widgets.Text as Phrase

/**
 * Muscle recovery (medium): up to 6 groups in two columns, a load bar or "Recovered" each; the card
 * footer always reads "Estimated recovery". Load bars stand in for the app's muscle map.
 */
@Composable
fun RecoveryLayout(content: Content<RecoveryBody>, ui: WidgetUi) {
    ContentCard(content, ui, { it.contentDescription }) { r ->
        val empty = r.empty
        if (empty != null) {
            Label(ui.text(Phrase(TextRes.LABEL_RECOVERY)))
            StateMessage(ui.text(empty))
        } else {
            Row(modifier = GlanceModifier.fillMaxWidth()) {
                Column(modifier = GlanceModifier.defaultWeight()) {
                    r.rows.take(3).forEach { RecoveryLine(it, r.colour, ui) }
                }
                Spacer(GlanceModifier.width(12.dp))
                Column(modifier = GlanceModifier.defaultWeight()) {
                    r.rows.drop(3).forEach { RecoveryLine(it, r.colour, ui) }
                }
            }
        }
    }
}

@Composable
private fun RecoveryLine(row: RecoveryRow, colour: MetricColour, ui: WidgetUi) {
    Row(modifier = GlanceModifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
        Text(
            row.group,
            modifier = GlanceModifier.defaultWeight(),
            style = TextStyle(color = WidgetColors.ink, fontSize = 12.sp),
            maxLines = 1,
        )
        if (row.recovered) {
            Secondary(ui.text(Phrase(TextRes.RECOVERED)), 11.sp)
        } else {
            LoadBar(row.loadFraction, colour, width = 36)
        }
    }
}
