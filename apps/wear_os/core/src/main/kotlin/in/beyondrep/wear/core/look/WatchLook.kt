package `in`.beyondrep.wear.core.look

import `in`.beyondrep.wear.core.glance.GlanceState
import `in`.beyondrep.wear.core.glance.Metric
import `in`.beyondrep.wear.core.session.WorkoutSummary
import java.time.Duration

/**
 * The metric colours, dark values only. Source of the values: `docs/DESIGN_SYSTEM.md`, "Metric colours".
 * `HEART` is its own token and is not the destructive red (`#FF8587`).
 */
enum class MetricColor(val argb: Long) {
    TRAINING(0xFFE49160),
    TIME(0xFFFFD54A),
    DISTANCE(0xFF5CC8FF),
    HEART(0xFFFF6B6B),
    ENERGY(0xFF4EE6B0),
    SLEEP(0xFFC1A9FF),
    ACTIVITY(0xFF9BD27E),
    BODY(0xFFFF8AC2),
    ;

    /** This colour for a shown value; null for a missing one ("—" or null), which is never coloured. */
    fun forValue(value: String?): MetricColor? = if (value == null || value == GlanceState.MISSING) null else this
}

fun metricColorOf(metric: Metric): MetricColor = when (metric) {
    Metric.SLEEP -> MetricColor.SLEEP
    Metric.RESTING_HR, Metric.HRV -> MetricColor.HEART
    Metric.STEPS -> MetricColor.ACTIVITY
}

/** Sleep stage colours (dark): shades of the sleep colour, per `docs/DESIGN_SYSTEM.md`, "Metric colours". */
enum class SleepStageShade(val argb: Long) {
    DEEP(0xFF5B48A8),
    CORE(0xFF8E7AE0),
    REM(0xFFC1A9FF),
    AWAKE(0xFFB5AA9F),
}

/** The energy band as the phone sends it on the wire. An unknown wire string has no band and no word. */
enum class EnergyBand(val wire: String, val word: String, val isWarning: Boolean) {
    GOOD("good", "Good", false),
    FAIR("fair", "Fair", false),
    LOW("low", "Low", true),
    ;

    companion object {
        /** Exact, case-sensitive match. */
        fun fromWire(wire: String): EnergyBand? = entries.firstOrNull { it.wire == wire }
    }
}

/** One labelled summary statistic; `spoken` is the full screen-reader text. */
data class StatLine(
    val label: String,
    val value: String,
    val unit: String?,
    val color: MetricColor?,
    val spoken: String,
)

object WatchLook {
    /** `m:ss`, or `h:mm:ss` from an hour on; a negative duration reads "0:00". */
    fun clock(duration: Duration): String {
        val total = maxOf(0L, duration.seconds)
        val hours = total / 3600
        val minutes = (total % 3600) / 60
        val seconds = total % 60
        return if (hours > 0) "%d:%02d:%02d".format(hours, minutes, seconds) else "%d:%02d".format(minutes, seconds)
    }

    /** Time, Sets, then Average heart rate only when it is known. */
    fun summaryLines(summary: WorkoutSummary): List<StatLine> {
        val time = clock(summary.elapsed)
        val lines = mutableListOf(
            StatLine("Time", time, null, MetricColor.TIME, "Time $time"),
            StatLine("Sets", summary.sets.toString(), null, null, "Sets ${summary.sets}"),
        )
        summary.averageHeartRate?.let {
            lines += StatLine("Average heart rate", it.toString(), "bpm", MetricColor.HEART, "Average heart rate $it beats per minute")
        }
        return lines
    }
}
