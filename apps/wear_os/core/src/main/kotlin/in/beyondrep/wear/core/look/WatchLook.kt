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

/** How tired a muscle group is, from its load on the wire. Dark values only. A recovered group has no level. */
enum class FatigueLevel(val argb: Long, val spoken: String) {
    LIGHT(0xFFE8C8A0, "light fatigue"),
    MODERATE(0xFFE49160, "moderate fatigue"),
    HEAVY(0xFFDF5A42, "heavy fatigue"),
    ;

    companion object {
        /** Null when recovered; light below 400, moderate below 700, else heavy (a boundary goes to the higher level). */
        fun of(loadMilli: Int, recovered: Boolean): FatigueLevel? = when {
            recovered -> null
            loadMilli < 400 -> LIGHT
            loadMilli < 700 -> MODERATE
            else -> HEAVY
        }
    }
}

/** The four words asked after a set. The RPE sent is unchanged. */
enum class EffortChoice(val word: String, val hint: String, val spoken: String, val rpe: Double) {
    EASY("Easy", "4+ left", "Easy, 4 or more reps left", 6.0),
    GOOD("Good", "2-3 left", "Good, 2 to 3 reps left", 7.5),
    HARD("Hard", "1 left", "Hard, 1 rep left", 9.0),
    MAX("Max", "0 left", "Max, 0 reps left", 10.0),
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
    /** "Chest, recovered" or "Chest, heavy fatigue, 70 percent load". */
    fun recoverySpoken(group: String, loadMilli: Int, recovered: Boolean): String {
        val level = FatigueLevel.of(loadMilli, recovered) ?: return "$group, recovered"
        return "$group, ${level.spoken}, ${loadMilli.coerceIn(0, 1000) / 10} percent load"
    }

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
