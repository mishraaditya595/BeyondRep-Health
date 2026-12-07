package `in`.beyondrep.wear.ui

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.role
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.wear.compose.material3.Text
import `in`.beyondrep.wear.core.glance.GlanceState
import `in`.beyondrep.wear.core.look.EnergyBand
import `in`.beyondrep.wear.core.look.MetricColor
import java.util.Locale

/** A line of text in the watch's type scale (sizes in sp, so they follow the system font scale). */
@Composable
fun BrText(
    text: String,
    modifier: Modifier = Modifier,
    color: Color = Palette.ink,
    size: Int = 12,
    weight: FontWeight = FontWeight.Normal,
    align: TextAlign? = null,
    maxLines: Int = Int.MAX_VALUE,
) {
    Text(
        text = text,
        modifier = modifier,
        color = color,
        fontSize = size.sp,
        fontWeight = weight,
        textAlign = align,
        maxLines = maxLines,
    )
}

/**
 * A rounded surface. With [onClick] it is one button for TalkBack and carries [description]
 * instead of reading its children; without, its children stay readable.
 */
@Composable
fun Surface(
    modifier: Modifier = Modifier,
    description: String? = null,
    onClick: (() -> Unit)? = null,
    radius: Int = 12,
    borderColor: Color? = null,
    content: @Composable BoxScope.() -> Unit,
) {
    val shape = RoundedCornerShape(radius.dp)
    var m = modifier.background(Palette.surface, shape)
    if (borderColor != null) m = m.border(1.dp, borderColor, shape)
    if (onClick != null) m = m.clickable(onClick = onClick)
    if (description != null) {
        m = m.semantics(mergeDescendants = true) {
            contentDescription = description
            if (onClick != null) role = Role.Button
        }
    }
    Box(m.padding(8.dp)) { content() }
}

/** A full-width button with a 44 dp minimum height. [prominent] is the accent fill; [destructive] draws the text in red. */
@Composable
fun BrButton(
    text: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    prominent: Boolean = false,
    destructive: Boolean = false,
    description: String? = null,
) {
    val fill = if (prominent) Palette.performance else Palette.surface
    val ink = when {
        prominent -> Palette.canvas
        destructive -> Palette.destructive
        else -> Palette.ink
    }
    var m = modifier
        .heightIn(min = 44.dp)
        .alpha(if (enabled) 1f else 0.4f)
        .background(fill, RoundedCornerShape(22.dp))
        .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
    if (description != null) m = m.semantics { contentDescription = description }
    Box(m.padding(horizontal = 12.dp, vertical = 8.dp), contentAlignment = Alignment.Center) {
        BrText(text, color = ink, size = 13, weight = FontWeight.Bold, align = TextAlign.Center)
    }
}

/** Sizes of a [MetricValue]: value and unit in sp. */
enum class MetricSize(val valueSp: Int, val unitSp: Int) { LARGE(24, 13), MEDIUM(20, 11), SMALL(13, 10) }

/**
 * A measurement: value and unit in the metric's colour. A missing value (null or "—") is a
 * dash in secondary with no unit; a missing value is never coloured.
 */
@Composable
fun MetricValue(
    value: String?,
    unit: String?,
    color: MetricColor?,
    size: MetricSize = MetricSize.MEDIUM,
    modifier: Modifier = Modifier,
) {
    if (value == null || value == GlanceState.MISSING) {
        Row(modifier) { BrText("—", color = Palette.secondary, size = size.valueSp, weight = FontWeight.Bold, maxLines = 1) }
        return
    }
    val tint = color?.let(Palette::metric) ?: Palette.ink
    Row(modifier, verticalAlignment = Alignment.Bottom, horizontalArrangement = Arrangement.spacedBy(3.dp)) {
        BrText(value, color = tint, size = size.valueSp, weight = FontWeight.Bold, maxLines = 1)
        unit?.let { BrText(it, color = tint, size = size.unitSp, weight = FontWeight.Bold, maxLines = 1) }
    }
}

/** Minutes and seconds of a duration, as the watch draws a running clock. */
fun clockText(seconds: Long): String =
    String.format(Locale.ROOT, "%d:%02d", seconds / 60, seconds % 60)

/** The same duration in words, so a screen reader does not read "12:34". */
fun clockSpoken(seconds: Long): String {
    val minutes = seconds / 60
    val rest = seconds % 60
    return "$minutes ${if (minutes == 1L) "minute" else "minutes"} " +
        "$rest ${if (rest == 1L) "second" else "seconds"}"
}

/**
 * One measurement with its name: the value drawn large in the metric's colour, the name below it,
 * and both read as one phrase so a screen reader never says a bare number.
 */
@Composable
fun LabelledMetric(
    label: String,
    value: String?,
    unit: String?,
    color: MetricColor?,
    spoken: String,
    size: MetricSize = MetricSize.LARGE,
    modifier: Modifier = Modifier,
) {
    Column(
        modifier.semantics(mergeDescendants = true) { contentDescription = spoken },
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        MetricValue(value, unit, color, size)
        BrText(label, color = Palette.secondary, size = 11)
    }
}

/** A screen or card title: 13 sp semibold ink. */
@Composable
fun BrTitle(text: String, modifier: Modifier = Modifier) {
    BrText(text, modifier = modifier, size = 13, weight = FontWeight.SemiBold)
}

/** A small pill tag. Hidden from screen readers; the card it sits on carries the spoken label. */
@Composable
fun BrTag(text: String, warning: Boolean = false, modifier: Modifier = Modifier) {
    Box(
        modifier
            .clearAndSetSemantics {}
            .background(if (warning) Palette.cautionSoft else Palette.accentSoft, RoundedCornerShape(50))
            .padding(horizontal = 8.dp, vertical = 2.dp),
    ) {
        BrText(text, color = if (warning) Palette.caution else Palette.performance, size = 11, weight = FontWeight.ExtraBold)
    }
}

/** The energy band word: a Low tag for the warning band, caption text otherwise, nothing for an unknown band. */
@Composable
fun BandMark(band: String) {
    val parsed = EnergyBand.fromWire(band) ?: return
    if (parsed.isWarning) {
        BrTag(parsed.word, warning = true)
    } else {
        Box(Modifier.clearAndSetSemantics {}) { BrText(parsed.word, color = Palette.band(parsed), size = 11) }
    }
}

/** The energy ring: [score] of 100 around a number, always in the energy colour. Drawn, so it needs no component library. */
@Composable
fun ScoreRing(score: Int, size: Int, modifier: Modifier = Modifier) {
    Box(modifier.size(size.dp), contentAlignment = Alignment.Center) {
        Canvas(Modifier.size(size.dp)) {
            val stroke = 6.dp.toPx()
            val inset = stroke / 2
            val arc = Size(this.size.width - stroke, this.size.height - stroke)
            drawArc(
                color = Palette.surface, startAngle = 0f, sweepAngle = 360f, useCenter = false,
                topLeft = Offset(inset, inset), size = arc, style = Stroke(stroke),
            )
            drawArc(
                color = Palette.energy, startAngle = -90f, sweepAngle = 360f * score.coerceIn(0, 100) / 100f, useCenter = false,
                topLeft = Offset(inset, inset), size = arc, style = Stroke(stroke, cap = StrokeCap.Round),
            )
        }
        BrText("$score", color = Palette.energy, size = 18, weight = FontWeight.Bold, maxLines = 1)
    }
}
