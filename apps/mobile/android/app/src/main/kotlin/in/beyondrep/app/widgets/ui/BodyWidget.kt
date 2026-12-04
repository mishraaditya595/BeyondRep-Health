package `in`.beyondrep.app.widgets.ui

import `in`.beyondrep.app.widgets.Content
import `in`.beyondrep.app.widgets.StatsBody
import androidx.compose.runtime.Composable

/** Body weight (small): latest weight and its date. */
@Composable
fun BodyLayout(content: Content<StatsBody>, ui: WidgetUi) {
    ContentCard(content, ui, { it.contentDescription }) { body ->
        body.stats.forEach { StatBlock(it, ui) }
    }
}
