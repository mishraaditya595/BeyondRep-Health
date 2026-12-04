package `in`.beyondrep.app.widgets.ui

import `in`.beyondrep.app.widgets.Content
import `in`.beyondrep.app.widgets.TextRes
import `in`.beyondrep.app.widgets.WeekBody
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceModifier
import androidx.glance.layout.Spacer
import androidx.glance.layout.height
import `in`.beyondrep.app.widgets.Text as Phrase

/** Weekly training (medium): Sunday-to-Saturday dots, "3 of 4 this week", training time. */
@Composable
fun WeeklyLayout(content: Content<WeekBody>, ui: WidgetUi) {
    ContentCard(content, ui, { it.contentDescription }) { w ->
        Label(ui.text(Phrase(TextRes.LABEL_WEEKLY)))
        WeekBlock(w, ui)
        Secondary(ui.text(Phrase(TextRes.LABEL_TRAINING_TIME)) + " " + w.trainingTime)
    }
}

/** Dots and the done/target line; "—" in secondary ink once the week is over. */
@Composable
fun WeekBlock(w: WeekBody, ui: WidgetUi) {
    val dots = w.dots
    if (dots == null) {
        MetricValue(ui.text(w.summary), w.colour, 20.sp)
        return
    }
    Spacer(GlanceModifier.height(4.dp))
    WeekDots(dots, w.colour)
    Spacer(GlanceModifier.height(4.dp))
    Title(ui.text(w.summary), 15.sp)
}
