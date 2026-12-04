package `in`.beyondrep.app.widgets.ui

import `in`.beyondrep.app.widgets.Content
import `in`.beyondrep.app.widgets.StatsBody
import androidx.compose.runtime.Composable

/** Metric (small): the one metric chosen for this widget (default Energy). */
@Composable
fun MetricLayout(content: Content<StatsBody>, ui: WidgetUi) {
    ContentCard(content, ui, { it.contentDescription }) { body ->
        body.stats.forEach { StatBlock(it, ui) }
    }
}
