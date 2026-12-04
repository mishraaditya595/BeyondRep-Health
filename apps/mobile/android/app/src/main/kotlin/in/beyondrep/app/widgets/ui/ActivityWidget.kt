package `in`.beyondrep.app.widgets.ui

import `in`.beyondrep.app.widgets.Content
import `in`.beyondrep.app.widgets.StatsBody
import androidx.compose.runtime.Composable

/** Activity (small): steps and active kcal. */
@Composable
fun ActivityLayout(content: Content<StatsBody>, ui: WidgetUi) {
    ContentCard(content, ui, { it.contentDescription }) { body ->
        PairedStats(body, ui)
    }
}
