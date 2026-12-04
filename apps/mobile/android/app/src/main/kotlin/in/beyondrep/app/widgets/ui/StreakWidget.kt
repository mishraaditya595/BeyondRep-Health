package `in`.beyondrep.app.widgets.ui

import `in`.beyondrep.app.widgets.Content
import `in`.beyondrep.app.widgets.StatsBody
import androidx.compose.runtime.Composable

/** Training streak (small): weeks in a row. */
@Composable
fun StreakLayout(content: Content<StatsBody>, ui: WidgetUi) {
    ContentCard(content, ui, { it.contentDescription }) { body ->
        body.stats.forEach { StatBlock(it, ui) }
    }
}
