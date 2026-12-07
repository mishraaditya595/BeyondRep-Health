package `in`.beyondrep.wear.ui

import androidx.compose.ui.graphics.Color
import `in`.beyondrep.wear.core.glance.Metric
import `in`.beyondrep.wear.core.glance.Tone
import `in`.beyondrep.wear.core.look.EnergyBand
import `in`.beyondrep.wear.core.look.FatigueLevel
import `in`.beyondrep.wear.core.look.MetricColor
import `in`.beyondrep.wear.core.look.SleepStageShade
import `in`.beyondrep.wear.core.look.metricColorOf

/**
 * Performance V2 dark tokens (docs/DESIGN_SYSTEM.md, "Metric colours" table), same values as Palette.swift.
 * The metric colours come from [MetricColor] in the core, so their values are defined once.
 */
object Palette {
    val canvas = Color(0xFF171513)
    val surface = Color(0xFF23211F)
    val ink = Color(0xFFF5F3F0)
    val secondary = Color(0xFFB5AA9F)
    val performance = Color(0xFFE49160)
    val caution = Color(0xFFFFD18B)
    val destructive = Color(0xFFFF8587)

    val accentSoft = Color(0xFF382C25)
    val cautionSoft = Color(0xFF473625)

    val training = Color(MetricColor.TRAINING.argb)
    val time = Color(MetricColor.TIME.argb)
    val distance = Color(MetricColor.DISTANCE.argb)
    val heart = Color(MetricColor.HEART.argb)
    val energy = Color(MetricColor.ENERGY.argb)
    val sleep = Color(MetricColor.SLEEP.argb)
    val activity = Color(MetricColor.ACTIVITY.argb)
    val body = Color(MetricColor.BODY.argb)

    fun metric(color: MetricColor): Color = Color(color.argb)

    /** The colour a status line is drawn in. */
    fun tone(tone: Tone): Color = when (tone) {
        Tone.GOOD -> performance
        Tone.NEUTRAL -> secondary
        Tone.CAUTION -> caution
    }

    /** The colour of a glance metric's value and chart. */
    fun accent(metric: Metric): Color = metric(metricColorOf(metric))

    /** The colour of a recovery bar by fatigue level. */
    fun fatigue(level: FatigueLevel): Color = Color(level.argb)

    fun stage(shade: SleepStageShade): Color = Color(shade.argb)

    /** The colour of an energy band word: caution for a warning band, otherwise secondary. */
    fun band(band: EnergyBand): Color = if (band.isWarning) caution else secondary
}
