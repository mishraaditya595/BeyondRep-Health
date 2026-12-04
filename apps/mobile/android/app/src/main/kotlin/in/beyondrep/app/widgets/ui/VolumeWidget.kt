package `in`.beyondrep.app.widgets.ui

import `in`.beyondrep.app.widgets.Content
import `in`.beyondrep.app.widgets.StatsBody
import androidx.compose.runtime.Composable

/** Training volume (small): this week's volume with unit. */
@Composable
fun VolumeLayout(content: Content<StatsBody>, ui: WidgetUi) {
    ContentCard(content, ui, { it.contentDescription }) { body ->
        body.stats.forEach { StatBlock(it, ui) }
    }
}
