package `in`.beyondrep.wear.core.complication

import `in`.beyondrep.wear.core.contracts.WatchTimestamp
import `in`.beyondrep.wear.core.glance.GlanceState
import `in`.beyondrep.wear.core.glance.LocalDay
import `in`.beyondrep.wear.core.store.SessionLine
import java.text.NumberFormat
import java.time.Duration
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.DateTimeParseException
import java.util.Locale

/** The complications, in the contract's order (shared with the Apple Watch). */
enum class WatchWidgetKind(val wire: String) {
    ENERGY("energy"), NEXT_WORKOUT("next_workout"), TRAIN("train"), WEEKLY("weekly"), SLEEP("sleep"),
    RESTING_HR("resting_hr"), HRV("hrv"), STEPS("steps"), ACTIVE_KCAL("active_kcal"), RECOVERY("recovery"),
}

/**
 * What one complication shows: `short` (`SHORT_TEXT`), `long` (`LONG_TEXT`), `gauge`
 * (`RANGED_VALUE`), `lines`, `dots` (Weekly) and `groups` (Recovery, at most 3).
 * `description` is the content description.
 */
data class ComplicationContent(
    val state: State,
    val short: String,
    val long: String,
    val description: String,
    val link: WatchLink,
    val gauge: Gauge? = null,
    val lines: List<String> = emptyList(),
    val dots: List<Int> = emptyList(),
    val groups: List<ComplicationSnapshot.Group> = emptyList(),
) {
    enum class State(val wire: String) { READY("ready"), OPEN_APP("open_app") }

    data class Gauge(val value: Int, val max: Int)
}

/**
 * Complication content from the snapshot, by the rules of the contract README ("Complication
 * cases"), which the golden cases pin (port of WatchWidgetContent.swift). Missing is "—", never 0;
 * health from another local date than [now]'s is missing; a session started 6 hours or more ago
 * is over.
 */
object WatchWidgetContent {
    val SESSION_LIMIT: Duration = Duration.ofHours(6)
    const val MISSING = GlanceState.MISSING

    fun isHealth(kind: WatchWidgetKind): Boolean = when (kind) {
        WatchWidgetKind.ENERGY, WatchWidgetKind.SLEEP, WatchWidgetKind.RESTING_HR, WatchWidgetKind.HRV,
        WatchWidgetKind.STEPS, WatchWidgetKind.ACTIVE_KCAL -> true
        WatchWidgetKind.NEXT_WORKOUT, WatchWidgetKind.TRAIN, WatchWidgetKind.WEEKLY, WatchWidgetKind.RECOVERY -> false
    }

    /** The session while it is still running at [now]. */
    fun activeSession(snapshot: ComplicationSnapshot?, now: Instant): SessionLine? {
        val session = snapshot?.session ?: return null
        return session.takeIf { Duration.between(it.startedAt, now) < SESSION_LIMIT }
    }

    /** The week while local [today] is within it (start plus 6 days). */
    fun currentWeek(snapshot: ComplicationSnapshot?, today: String): ComplicationSnapshot.Week? {
        val week = snapshot?.training?.week ?: return null
        val last = day(week.weekStartLocalDate)?.plusDays(6) ?: return null
        val now = day(today) ?: return null
        return week.takeIf { !now.isAfter(last) }
    }

    private fun day(text: String): LocalDate? = try {
        LocalDate.parse(text)
    } catch (_: DateTimeParseException) {
        null
    }

    fun content(kind: WatchWidgetKind, snapshot: ComplicationSnapshot?, now: Instant, zone: ZoneId): ComplicationContent {
        if (snapshot == null) {
            val open = text(WatchWidgetText.OPEN_APP)
            return ComplicationContent(ComplicationContent.State.OPEN_APP, "", open, open, WatchLink.HOME)
        }
        val today = LocalDay.string(LocalDay.date(now, zone))
        val health = if (snapshot.localDate == today) snapshot.health else null
        val session = activeSession(snapshot, now)

        return when (kind) {
            WatchWidgetKind.ENERGY -> {
                val score = health?.energyScore
                val word = bandWord(health?.energyBand)
                if (score == null || word == null) return missing(kind)
                val lines = mutableListOf(score.toString(), word)
                health?.asOfUtc?.let(WatchTimestamp::instant)?.let {
                    lines += text(WatchWidgetText.AS_OF, clock(it, zone, snapshot.uses24h))
                }
                ready(
                    kind, score.toString(), text(WatchWidgetText.INLINE_ENERGY, score.toString(), word),
                    gauge = ComplicationContent.Gauge(score, 100), lines = lines,
                )
            }

            WatchWidgetKind.NEXT_WORKOUT -> {
                if (session != null) {
                    val resume = text(WatchWidgetText.RESUME)
                    return ready(
                        kind, resume, text(WatchWidgetText.JOINED, resume, session.title), link = WatchLink.WORKOUT,
                        lines = listOf(resume, session.title),
                    )
                }
                val up = snapshot.today
                    // A round length means a program is active whose Next workout did not reach the watch.
                    ?: return if (snapshot.training?.roundLength != null) missing(kind, link = WatchLink.TRAIN)
                    else missing(kind, text(WatchWidgetText.CHOOSE_PROGRAM), WatchLink.TRAIN)
                if (up.localDate != today) return missing(kind, text(WatchWidgetText.OPEN_TO_UPDATE), WatchLink.HOME)
                val lines = mutableListOf(up.title)
                val position = snapshot.training?.nextPosition
                val length = snapshot.training?.roundLength
                val short: String
                val long: String
                if (position != null && length != null) {
                    val of = text(WatchWidgetText.POSITION_OF, position.toString(), length.toString())
                    short = text(WatchWidgetText.FRACTION, position.toString(), length.toString())
                    long = text(WatchWidgetText.JOINED, up.title, of)
                    lines += of
                } else {
                    short = MISSING
                    long = up.title
                }
                if (up.exerciseCount != null && up.setCount != null) lines += countText(up.exerciseCount, up.setCount)
                ready(kind, short, long, lines = lines)
            }

            WatchWidgetKind.TRAIN -> {
                if (session != null) {
                    val resume = text(WatchWidgetText.RESUME)
                    return ready(kind, resume, text(WatchWidgetText.JOINED, resume, session.title), link = WatchLink.WORKOUT)
                }
                val train = text(WatchWidgetText.TRAIN)
                ready(kind, train, train)
            }

            WatchWidgetKind.WEEKLY -> {
                val week = currentWeek(snapshot, today) ?: return missing(kind)
                val done = week.workoutsDone.toString()
                val target = week.target
                    ?: return ready(kind, done, text(WatchWidgetText.WEEK_DONE, done), dots = week.dayCounts)
                ready(
                    kind, text(WatchWidgetText.FRACTION, done, target.toString()),
                    text(WatchWidgetText.WEEK_OF_TARGET, done, target.toString()),
                    gauge = ComplicationContent.Gauge(week.workoutsDone, target), dots = week.dayCounts,
                )
            }

            WatchWidgetKind.SLEEP -> {
                val minutes = health?.asleepMinutes ?: return missing(kind)
                val value = GlanceState.sleepText(minutes)
                val lines = mutableListOf(value)
                health?.sleepScore?.let { lines += text(WatchWidgetText.SLEEP_SCORE_LINE, it.toString()) }
                ready(kind, value, text(WatchWidgetText.INLINE_SLEPT, value), lines = lines)
            }

            WatchWidgetKind.RESTING_HR -> {
                val bpm = health?.restingHrBpm ?: return missing(kind)
                ready(kind, bpm.toString(), text(WatchWidgetText.INLINE_RESTING, bpm.toString()))
            }

            WatchWidgetKind.HRV -> {
                val ms = health?.hrvMs ?: return missing(kind)
                ready(kind, ms.toString(), text(WatchWidgetText.INLINE_HRV, ms.toString()))
            }

            WatchWidgetKind.STEPS -> {
                val steps = health?.steps ?: return missing(kind)
                val value = count(steps.toLong())
                ready(kind, value, text(WatchWidgetText.INLINE_STEPS, value))
            }

            WatchWidgetKind.ACTIVE_KCAL -> {
                val kcal = health?.activeKcal ?: return missing(kind)
                ready(kind, kcal.toString(), text(WatchWidgetText.INLINE_KCAL, kcal.toString()))
            }

            WatchWidgetKind.RECOVERY -> {
                val training = snapshot.training?.takeIf { it.localDate == today } ?: return missing(kind)
                if (training.recovery.isEmpty()) return missing(kind, text(WatchWidgetText.NO_RECOVERY))
                val total = training.recovery.size
                val done = training.recovery.count { it.recovered }
                val shown = training.recovery.take(3)
                ready(
                    kind, text(WatchWidgetText.FRACTION, done.toString(), total.toString()),
                    text(WatchWidgetText.RECOVERED_OF, done.toString(), total.toString()),
                    gauge = ComplicationContent.Gauge(done, total),
                    lines = shown.map { it.group } + text(WatchWidgetText.ESTIMATED_RECOVERY), groups = shown,
                )
            }
        }
    }

    // Helpers

    internal fun text(key: WatchWidgetText, vararg args: String): String = WatchWidgetStrings.text(key, *args)

    private fun label(kind: WatchWidgetKind): String = text(
        when (kind) {
            WatchWidgetKind.ENERGY -> WatchWidgetText.LABEL_ENERGY
            WatchWidgetKind.NEXT_WORKOUT -> WatchWidgetText.LABEL_NEXT_WORKOUT
            WatchWidgetKind.TRAIN -> WatchWidgetText.TRAIN
            WatchWidgetKind.WEEKLY -> WatchWidgetText.LABEL_WEEKLY
            WatchWidgetKind.SLEEP -> WatchWidgetText.LABEL_SLEEP
            WatchWidgetKind.RESTING_HR -> WatchWidgetText.LABEL_RESTING_HR
            WatchWidgetKind.HRV -> WatchWidgetText.LABEL_HRV
            WatchWidgetKind.STEPS -> WatchWidgetText.LABEL_STEPS
            WatchWidgetKind.ACTIVE_KCAL -> WatchWidgetText.LABEL_ACTIVE_KCAL
            WatchWidgetKind.RECOVERY -> WatchWidgetText.LABEL_RECOVERY
        },
    )

    private fun defaultLink(kind: WatchWidgetKind): WatchLink = when (kind) {
        WatchWidgetKind.ENERGY -> WatchLink.ENERGY
        WatchWidgetKind.NEXT_WORKOUT -> WatchLink.TODAY
        WatchWidgetKind.TRAIN, WatchWidgetKind.WEEKLY -> WatchLink.TRAIN
        WatchWidgetKind.SLEEP -> WatchLink.SLEEP
        WatchWidgetKind.RESTING_HR -> WatchLink.HEART
        WatchWidgetKind.HRV -> WatchLink.HRV
        WatchWidgetKind.STEPS -> WatchLink.STEPS
        WatchWidgetKind.ACTIVE_KCAL -> WatchLink.HOME
        WatchWidgetKind.RECOVERY -> WatchLink.RECOVERY
    }

    private fun ready(
        kind: WatchWidgetKind, short: String, long: String, link: WatchLink? = null,
        gauge: ComplicationContent.Gauge? = null, lines: List<String> = emptyList(), dots: List<Int> = emptyList(),
        groups: List<ComplicationSnapshot.Group> = emptyList(),
    ) = ComplicationContent(
        ComplicationContent.State.READY, short, long, long, link ?: defaultLink(kind), gauge, lines, dots, groups,
    )

    private fun missing(kind: WatchWidgetKind, long: String? = null, link: WatchLink? = null) = ComplicationContent(
        ComplicationContent.State.READY, MISSING, long ?: MISSING,
        text(WatchWidgetText.LABEL_NOT_AVAILABLE, label(kind)), link ?: defaultLink(kind),
    )

    private fun bandWord(band: String?): String? = when (band) {
        "good" -> text(WatchWidgetText.BAND_GOOD)
        "fair" -> text(WatchWidgetText.BAND_FAIR)
        "low" -> text(WatchWidgetText.BAND_LOW)
        else -> null
    }

    private fun countText(exercises: Int, sets: Int): String {
        val e = if (exercises == 1) text(WatchWidgetText.EXERCISE_ONE) else text(WatchWidgetText.EXERCISE_MANY, exercises.toString())
        val s = if (sets == 1) text(WatchWidgetText.SET_ONE) else text(WatchWidgetText.SET_MANY, sets.toString())
        return text(WatchWidgetText.COUNT_PAIR, e, s)
    }

    /** en-US grouping ("6,400") whatever the watch's locale, as the cases pin. */
    fun count(value: Long): String = NumberFormat.getIntegerInstance(Locale.US).format(value)

    /**
     * "8:42 AM" (plain ASCII space, uppercase marker) or "08:42". An explicit pattern, because a
     * localized time style may put U+202F NARROW NO-BREAK SPACE before the marker on newer JDKs.
     */
    fun clock(at: Instant, zone: ZoneId, uses24h: Boolean): String =
        DateTimeFormatter.ofPattern(if (uses24h) "HH:mm" else "h:mm a", Locale.US).withZone(zone).format(at)
}
