package `in`.beyondrep.app.widgets.ui

import `in`.beyondrep.app.R
import `in`.beyondrep.app.widgets.Content
import `in`.beyondrep.app.widgets.Footer
import `in`.beyondrep.app.widgets.Format
import `in`.beyondrep.app.widgets.MetricColour
import `in`.beyondrep.app.widgets.Stat
import `in`.beyondrep.app.widgets.StatsBody
import `in`.beyondrep.app.widgets.TextRes
import `in`.beyondrep.app.widgets.WidgetContent
import androidx.compose.runtime.Composable
import androidx.compose.ui.unit.DpSize
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.glance.GlanceModifier
import androidx.glance.Image
import androidx.glance.ImageProvider
import androidx.glance.LocalSize
import androidx.glance.action.clickable
import androidx.glance.appwidget.LinearProgressIndicator
import androidx.glance.appwidget.appWidgetBackground
import androidx.glance.appwidget.cornerRadius
import androidx.glance.background
import androidx.glance.layout.Alignment
import androidx.glance.layout.Box
import androidx.glance.layout.Column
import androidx.glance.layout.ColumnScope
import androidx.glance.layout.Row
import androidx.glance.layout.Spacer
import androidx.glance.layout.fillMaxSize
import androidx.glance.layout.fillMaxWidth
import androidx.glance.layout.height
import androidx.glance.layout.padding
import androidx.glance.layout.size
import androidx.glance.layout.width
import androidx.glance.semantics.contentDescription
import androidx.glance.semantics.semantics
import androidx.glance.semantics.testTag
import androidx.glance.text.FontWeight
import androidx.glance.text.Text
import androidx.glance.text.TextStyle
import androidx.glance.unit.ColorProvider
import `in`.beyondrep.app.widgets.Text as Phrase

/** Glance `SizeMode.Responsive` sizes: small 2x2, medium 4x2, large 4x4 cells. */
object WidgetSizes {
    val SMALL = DpSize(110.dp, 110.dp)
    val MEDIUM = DpSize(250.dp, 110.dp)
    val LARGE = DpSize(250.dp, 250.dp)
}

@Composable
fun isWide(): Boolean = LocalSize.current.width >= WidgetSizes.MEDIUM.width

@Composable
fun isTall(): Boolean = LocalSize.current.height >= WidgetSizes.LARGE.height

/** Filled card, radius 22, padding 16; the whole card opens [link] and speaks [description]. */
@Composable
fun WidgetCard(link: String, description: String, ui: WidgetUi, content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier = GlanceModifier
            .fillMaxSize()
            .appWidgetBackground()
            .cornerRadius(22.dp)
            .background(WidgetColors.surface)
            .padding(16.dp)
            .clickable(ui.open(link))
            .semantics { contentDescription = description },
        content = content,
    )
}

/**
 * Renders [content]: the no-snapshot card, or a card around [body] with the footer line. The card's
 * content description is [describe] of the body plus the footer.
 */
@Composable
fun <T> ContentCard(
    content: Content<T>,
    ui: WidgetUi,
    describe: (T) -> List<Phrase>,
    body: @Composable ColumnScope.(T) -> Unit,
) {
    when (content) {
        is Content.NoSnapshot -> NoSnapshotCard(ui)
        is Content.Ready -> {
            val footer = footerText(content.footer)
            // Two direct children at most (body, footer): Glance keeps only the first 10 children
            // of any container, silently.
            WidgetCard(content.link, ui.describe(describe(content.body) + listOfNotNull(footer)), ui) {
                Column(modifier = GlanceModifier.fillMaxWidth().defaultWeight()) {
                    body(content.body)
                }
                if (footer != null) Secondary(ui.text(footer), 11.sp)
            }
        }
    }
}

private fun footerText(footer: Footer?): Phrase? = when (footer) {
    Footer.UPDATE -> Phrase(TextRes.OPEN_TO_UPDATE)
    Footer.ESTIMATE -> Phrase(TextRes.ESTIMATED_RECOVERY)
    null -> null
}

/** Logo plus "Open BeyondRep to set up"; tap opens the app, whose sign-in gate takes over. */
@Composable
fun NoSnapshotCard(ui: WidgetUi) {
    val message = ui.text(WidgetContent.noSnapshotText)
    WidgetCard(WidgetContent.noSnapshotLink, message, ui) {
        Image(
            provider = ImageProvider(R.mipmap.ic_launcher),
            contentDescription = null,
            modifier = GlanceModifier.size(32.dp),
        )
        Spacer(GlanceModifier.height(8.dp))
        StateMessage(message)
    }
}

/** A sentence in place of values ("Connect health in BeyondRep"). */
@Composable
fun StateMessage(text: String) {
    Text(text, style = TextStyle(color = WidgetColors.inkSecondary, fontSize = 13.sp), maxLines = 3)
}

/** Small label above a value, in secondary ink. */
@Composable
fun Label(text: String) {
    Text(
        text,
        style = TextStyle(color = WidgetColors.inkSecondary, fontSize = 13.sp, fontWeight = FontWeight.Medium),
        maxLines = 1,
    )
}

/** Title in ink (workout names). */
@Composable
fun Title(text: String, size: TextUnit = 17.sp) {
    Text(text, style = TextStyle(color = WidgetColors.ink, fontSize = size, fontWeight = FontWeight.Bold), maxLines = 1)
}

/** Secondary line ("As of 8:42", counts, dates). */
@Composable
fun Secondary(text: String, size: TextUnit = 12.sp) {
    Text(text, style = TextStyle(color = WidgetColors.inkSecondary, fontSize = size), maxLines = 1)
}

/** Coloured tag word, e.g. the energy band (amber for Low). */
@Composable
fun Tag(text: String, colour: MetricColour) {
    Text(
        text,
        style = TextStyle(color = WidgetColors.of(colour), fontSize = 13.sp, fontWeight = FontWeight.Bold),
        maxLines = 1,
    )
}

/**
 * Big number with a small unit ("8,400" + "kg"). A missing value is "—" in secondary ink, never a
 * metric colour.
 */
@Composable
fun MetricValue(value: String, colour: MetricColour, size: TextUnit = 32.sp, unitText: String? = null) {
    val ink: ColorProvider = if (value == Format.MISSING) WidgetColors.inkSecondary else WidgetColors.of(colour)
    if (unitText != null && value != Format.MISSING) {
        Row(verticalAlignment = Alignment.Bottom) {
            Text(value, style = valueStyle(ink, size), maxLines = 1)
            Text(
                " $unitText",
                style = TextStyle(color = ink, fontSize = 13.sp, fontWeight = FontWeight.Medium),
                maxLines = 1,
            )
        }
        return
    }
    val space = value.lastIndexOf(' ')
    val unit = if (space > 0) value.substring(space + 1) else ""
    if (unit.isNotEmpty() && unit.all { it.isLetter() }) {
        Row(verticalAlignment = Alignment.Bottom) {
            Text(value.substring(0, space), style = valueStyle(ink, size), maxLines = 1)
            Text(
                " $unit",
                style = TextStyle(color = ink, fontSize = 13.sp, fontWeight = FontWeight.Medium),
                maxLines = 1,
            )
        }
    } else {
        Text(value, style = valueStyle(ink, size), maxLines = 1)
    }
}

private fun valueStyle(colour: ColorProvider, size: TextUnit) =
    TextStyle(color = colour, fontSize = size, fontWeight = FontWeight.Bold)

/** Label, value (or message), then the stale "As of" note and detail unless the font is very large. */
@Composable
fun StatBlock(stat: Stat, ui: WidgetUi, size: TextUnit = 32.sp) {
    Label(ui.text(stat.label))
    val message = stat.message
    if (message != null) {
        StateMessage(ui.text(message))
        return
    }
    MetricValue(stat.value, stat.colour, size, stat.unit?.let { ui.text(it) })
    if (!ui.largeText) {
        stat.detail?.let { Secondary(ui.text(it)) }
        stat.note?.let { Secondary(ui.text(it)) }
    }
}

/** The one message every stat shares ("Connect health in BeyondRep"), shown once; else null. */
fun sharedMessage(body: StatsBody): Phrase? {
    val first = body.stats.firstOrNull()?.message ?: return null
    return if (body.stats.all { it.message == first }) first else null
}

/** Two stats stacked in a small card (Activity, Heart): value then label, one stale note at the end. */
@Composable
fun PairedStats(body: StatsBody, ui: WidgetUi) {
    val shared = sharedMessage(body)
    if (shared != null) {
        StateMessage(ui.text(shared))
        return
    }
    body.stats.forEach { stat ->
        val message = stat.message
        if (message != null) {
            StateMessage(ui.text(message))
        } else {
            MetricValue(stat.value, stat.colour, 20.sp, stat.unit?.let { ui.text(it) })
        }
        Secondary(ui.text(stat.label), 11.sp)
    }
    if (!ui.largeText) body.stats.firstNotNullOfOrNull { it.note }?.let { Secondary(ui.text(it), 11.sp) }
}

/** Test tag of each week dot. */
const val WEEK_DOT_TAG = "week_dot"

/**
 * Seven Sunday-to-Saturday dots: filled in the training colour on days with a workout. Exactly
 * seven Row children (the gap is padding inside each), since Glance drops children after the 10th.
 */
@Composable
fun WeekDots(dots: List<Int>, colour: MetricColour) {
    Row(verticalAlignment = Alignment.CenterVertically) {
        dots.forEachIndexed { index, count ->
            Box(modifier = GlanceModifier.padding(end = if (index < dots.lastIndex) 6.dp else 0.dp)) {
                Box(
                    modifier = GlanceModifier
                        .size(12.dp)
                        .cornerRadius(6.dp)
                        .background(if (count > 0) WidgetColors.of(colour) else WidgetColors.track)
                        .semantics { testTag = WEEK_DOT_TAG },
                ) {}
            }
        }
    }
}

/** Horizontal load bar, [fraction] 0..1 of the group's load. */
@Composable
fun LoadBar(fraction: Float, colour: MetricColour, width: Int = 56) {
    LinearProgressIndicator(
        progress = fraction.coerceIn(0f, 1f),
        modifier = GlanceModifier.width(width.dp).height(6.dp).cornerRadius(3.dp),
        color = WidgetColors.of(colour),
        backgroundColor = WidgetColors.track,
    )
}
