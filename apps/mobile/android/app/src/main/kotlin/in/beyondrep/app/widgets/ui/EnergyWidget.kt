package `in`.beyondrep.app.widgets.ui

import `in`.beyondrep.app.widgets.Content
import `in`.beyondrep.app.widgets.EnergyBody
import `in`.beyondrep.app.widgets.TextRes
import androidx.compose.runtime.Composable
import `in`.beyondrep.app.widgets.Text as Phrase

/** Energy (small): score in mint, band word, "As of 8:42"; learning shows "N days to learn". */
@Composable
fun EnergyLayout(content: Content<EnergyBody>, ui: WidgetUi) {
    ContentCard(content, ui, { it.contentDescription }) { e ->
        Label(ui.text(Phrase(TextRes.LABEL_ENERGY)))
        EnergyBlock(e, ui)
    }
}

/** Score, band tag, learning or "As of" line; the message instead when health is not connected. */
@Composable
fun EnergyBlock(e: EnergyBody, ui: WidgetUi) {
    val message = e.message
    if (message != null) {
        StateMessage(ui.text(message))
        return
    }
    MetricValue(e.score, e.colour)
    e.bandText?.let { Tag(ui.text(it), e.tagColour) }
    e.learning?.let { Secondary(ui.text(it)) }
    if (!ui.largeText) e.asOf?.let { Secondary(ui.text(Phrase(TextRes.AS_OF, listOf(it)))) }
}
