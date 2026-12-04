package `in`.beyondrep.app.widgets.ui

import `in`.beyondrep.app.widgets.Content
import `in`.beyondrep.app.widgets.NextWorkoutBody
import androidx.compose.runtime.Composable

/** Next workout (small, medium): "Resume" while a session runs; medium adds program and muscle groups. */
@Composable
fun NextWorkoutLayout(content: Content<NextWorkoutBody>, ui: WidgetUi) {
    val wide = isWide()
    ContentCard(content, ui, { it.contentDescription }) { s ->
        SessionBlock(s, ui, wide)
    }
}

/**
 * Label ("Resume" or "Next workout"), title, then position and counts; [wide] joins them with the
 * program title and muscle groups. "Choose a program in BeyondRep" when there is nothing to show.
 */
@Composable
fun SessionBlock(s: NextWorkoutBody, ui: WidgetUi, wide: Boolean) {
    Tag(ui.text(s.label), s.colour)
    val message = s.message
    if (message != null) {
        StateMessage(ui.text(message))
        return
    }
    s.title?.let { Title(it) }
    val position = s.position?.let(ui.text)
    val counts = s.counts?.let(ui.text)
    if (wide) {
        listOfNotNull(s.program, position).joinToString(" · ").takeIf { it.isNotEmpty() }?.let { Secondary(it) }
        if (!ui.largeText) {
            listOfNotNull(counts, s.muscles).joinToString(" · ").takeIf { it.isNotEmpty() }?.let { Secondary(it) }
        }
    } else {
        position?.let { Secondary(it) }
        if (!ui.largeText) counts?.let { Secondary(it) }
    }
}
