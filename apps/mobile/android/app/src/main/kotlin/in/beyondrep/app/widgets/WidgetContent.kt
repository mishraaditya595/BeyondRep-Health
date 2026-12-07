package `in`.beyondrep.app.widgets

import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.temporal.ChronoUnit
import java.util.Locale

// Pure widget content and states (spec "Catalogue" and "States"). No Android, Glance or R types.
// Everything here is evaluated from the snapshot and the device clock; scores are never recomputed.

enum class WidgetKind {
    TODAY, NEXT_WORKOUT, ENERGY, WEEKLY, RECOVERY, SLEEP, HEALTH_OVERVIEW, VOLUME, STREAK, ACTIVITY,
    HEART, BODY, METRIC,
}

enum class Metric(val key: String) {
    ENERGY("energy"), SLEEP("sleep"), STEPS("steps"), ACTIVE_KCAL("active_kcal"),
    RESTING_HR("resting_hr"), HRV("hrv"), WEIGHT("weight"), VOLUME("volume"), STREAK("streak"),
    WORKOUTS_WEEK("workouts_week");

    companion object {
        fun fromKey(key: String?): Metric = entries.firstOrNull { it.key == key } ?: ENERGY
    }
}

enum class MetricColour {
    TRAINING, ENERGY, SLEEP, HEART, ACTIVITY, BODY, TIME, NEUTRAL, AMBER,

    /** Recovery bar fatigue levels (light, moderate, heavy). */
    FATIGUE_LIGHT, FATIGUE_MODERATE, FATIGUE_HEAVY,
}

enum class HealthState { NOT_CONNECTED, EXPIRED, STALE, FRESH }

/** Footer line: [UPDATE] "Open BeyondRep to update", [ESTIMATE] "Estimated recovery". */
enum class Footer { UPDATE, ESTIMATE }

/**
 * Every user-visible sentence or label. Task 4 maps each entry to `R.string.widget_<name lowercase>`
 * and Task 5 writes the English in strings.xml from the doc comments below. Content descriptions
 * are lists of [Text] that the UI joins with ", ".
 */
enum class TextRes {
    /** "Connect health in BeyondRep" */ CONNECT_HEALTH,
    /** "Open BeyondRep to set up" */ OPEN_TO_SET_UP,
    /** "Open BeyondRep to update" */ OPEN_TO_UPDATE,
    /** "Estimated recovery" */ ESTIMATED_RECOVERY,
    /** "Resume" */ RESUME,
    /** "%1$s of %2$s this week" */ WEEK_OF_TARGET,
    /** "%1$s this week" */ WEEK_DONE,
    /** "%1$s days to learn" (2 or more) */ DAYS_TO_LEARN,
    /** "1 day to learn" */ DAY_TO_LEARN,
    /** "Load %1$s" (muscle group load, spoken for a not yet recovered row) */ LOAD_PERCENT,
    /** "light fatigue" (spoken before the load of a not yet recovered row) */ FATIGUE_LIGHT,
    /** "moderate fatigue" */ FATIGUE_MODERATE,
    /** "heavy fatigue" */ FATIGUE_HEAVY,
    /** "As of %1$s" */ AS_OF,
    /** "bpm" */ UNIT_BPM,
    /** "ms" */ UNIT_MS,
    /** "Recovered" */ RECOVERED,
    /** "Not available" */ NOT_AVAILABLE,
    /** "%1$s" (a value already formatted by Format) */ VALUE,
    /** "Good" */ BAND_GOOD,
    /** "Fair" */ BAND_FAIR,
    /** "Low" */ BAND_LOW,
    /** "Energy" */ LABEL_ENERGY,
    /** "Sleep" */ LABEL_SLEEP,
    /** "Steps" */ LABEL_STEPS,
    /** "Active kcal" */ LABEL_ACTIVE_KCAL,
    /** "Resting HR" */ LABEL_RESTING_HR,
    /** "HRV" */ LABEL_HRV,
    /** "Weight" */ LABEL_WEIGHT,
    /** "Volume" */ LABEL_VOLUME,
    /** "Weeks in a row" */ LABEL_STREAK,
    /** "Workouts this week" */ LABEL_WORKOUTS_WEEK,
    /** "Training time" */ LABEL_TRAINING_TIME,
    /** "Weekly training" */ LABEL_WEEKLY,
    /** "Muscle recovery" */ LABEL_RECOVERY,
    /** "Next workout" */ LABEL_NEXT_WORKOUT,
    /** "Deep" */ LABEL_DEEP,
    /** "REM" */ LABEL_REM,
    /** "Core" */ LABEL_CORE,
    /** "Sleep score" */ LABEL_SLEEP_SCORE,
    /** "%1$s of %2$s" (position in the program round) */ POSITION_OF,
    /** "%1$s exercises, %2$s sets" */ EXERCISES_SETS,
    /** "Choose a program in BeyondRep" */ CHOOSE_PROGRAM,
    /** "No muscle groups yet" */ NO_RECOVERY,
    /** "%1$s %2$s" (a label then its value, e.g. "Sleep 7h 15m"; UI only) */ LABELLED_VALUE,
    /** "%1$s · %2$s" (two details on one line; UI only) */ JOINED,
}

data class Text(val res: TextRes, val args: List<String> = emptyList())

private fun t(res: TextRes, vararg args: String) = Text(res, args.toList())
private fun value(v: String) = t(TextRes.VALUE, v)

sealed interface Content<out T> {
    object NoSnapshot : Content<Nothing>

    data class Ready<T>(val body: T, val footer: Footer?, val link: String) : Content<T>
}

class ContentInputs(
    val snapshot: Snapshot?,
    val now: Instant,
    val zone: ZoneId,
    val locale: Locale = Locale.getDefault(),
)

/** One labelled value. [value] is formatted or [Format.MISSING]; [message] replaces it when set. */
data class Stat(
    val label: Text,
    val value: String,
    val colour: MetricColour,
    val note: Text?,
    val message: Text?,
    val contentDescription: List<Text>,
    /** Extra detail line, e.g. the weight's measured date; the stale "As of" stays in [note]. */
    val detail: Text? = null,
    /** Small unit shown after the value ("bpm"); null when the value carries its own. */
    val unit: Text? = null,
)

data class StatsBody(val stats: List<Stat>, val contentDescription: List<Text>)

data class EnergyBody(
    val score: String,
    val band: Band?,
    val bandText: Text?,
    val colour: MetricColour,
    val tagColour: MetricColour,
    val asOf: String?,
    val learning: Text?,
    /** "As of <time>" when the health values are stale and a score is shown; else null. */
    val staleNote: Text?,
    val stale: Boolean,
    val message: Text?,
    val contentDescription: List<Text>,
)

data class NextWorkoutBody(
    val resume: Boolean,
    val label: Text,
    val title: String?,
    val program: String?,
    val position: Text?,
    val counts: Text?,
    val muscles: String?,
    val message: Text?,
    val colour: MetricColour,
    val link: String,
    val contentDescription: List<Text>,
)

/** [dots] (Sunday to Saturday counts) and [todayIndex] are null when the week block is hidden. */
data class WeekBody(
    val dots: List<Int>?,
    val todayIndex: Int?,
    val summary: Text,
    val trainingTime: String,
    val colour: MetricColour,
    val contentDescription: List<Text>,
)

/** [colour] is the fatigue colour of a not yet recovered row; [MetricColour.TRAINING] (unused) when recovered. */
data class RecoveryRow(val group: String, val loadFraction: Float, val recovered: Boolean, val colour: MetricColour)

data class RecoveryBody(
    val rows: List<RecoveryRow>,
    val empty: Text?,
    val colour: MetricColour,
    val contentDescription: List<Text>,
)

data class SleepBar(val label: Text, val value: String, val minutes: Int?)

data class SleepBody(
    val asleep: String,
    val score: String,
    val bars: List<SleepBar>,
    val colour: MetricColour,
    val note: Text?,
    val message: Text?,
    val contentDescription: List<Text>,
)

data class TodayBody(
    val session: NextWorkoutBody,
    val energy: EnergyBody,
    val sleep: Stat,
    val week: WeekBody,
    /** Large size only: steps, resting HR. */
    val extras: List<Stat>,
    val contentDescription: List<Text>,
)

object WidgetContent {
    private const val MAX_RECOVERY_ROWS = 6

    fun isExpired(s: Snapshot, now: Instant): Boolean = !now.isBefore(s.expiresAt)

    fun weekCurrent(s: Snapshot, now: Instant, zone: ZoneId): Boolean {
        val today = now.atZone(zone).toLocalDate()
        val start = s.training.week.weekStart
        return !today.isBefore(start) && !today.isAfter(start.plusDays(6))
    }

    fun healthState(s: Snapshot, now: Instant): HealthState = when {
        s.health == null -> HealthState.NOT_CONNECTED
        isExpired(s, now) -> HealthState.EXPIRED
        s.health.stale -> HealthState.STALE
        else -> HealthState.FRESH
    }

    /** The no-snapshot message for every kind: "Open BeyondRep to set up", tap [Links.today]. */
    val noSnapshotText: Text = t(TextRes.OPEN_TO_SET_UP)

    /** Tap target for [Content.NoSnapshot]: the app's sign-in gate takes over. */
    val noSnapshotLink: String = Links.today()

    fun forKind(kind: WidgetKind, i: ContentInputs, metric: Metric = Metric.ENERGY): Content<*> = when (kind) {
        WidgetKind.TODAY -> today(i)
        WidgetKind.NEXT_WORKOUT -> nextWorkout(i)
        WidgetKind.ENERGY -> energy(i)
        WidgetKind.WEEKLY -> weekly(i)
        WidgetKind.RECOVERY -> recovery(i)
        WidgetKind.SLEEP -> sleep(i)
        WidgetKind.HEALTH_OVERVIEW -> healthOverview(i)
        WidgetKind.VOLUME -> volume(i)
        WidgetKind.STREAK -> streak(i)
        WidgetKind.ACTIVITY -> activity(i)
        WidgetKind.HEART -> heart(i)
        WidgetKind.BODY -> body(i)
        WidgetKind.METRIC -> metric(i, metric)
    }

    fun today(i: ContentInputs): Content<TodayBody> {
        val c = Ctx(i) ?: return Content.NoSnapshot
        val session = c.nextWorkoutBody()
        val energy = c.energyBody()
        val sleep = c.healthStat(TextRes.LABEL_SLEEP, MetricColour.SLEEP) { Format.duration(it.sleep?.asleepMinutes) }
        val week = c.weekBody()
        val extras = listOf(stepsStat(c), restingStat(c))
        val desc = session.contentDescription + energy.contentDescription + sleep.contentDescription +
            week.contentDescription
        return Content.Ready(TodayBody(session, energy, sleep, week, extras, desc), c.footer(), Links.today())
    }

    fun nextWorkout(i: ContentInputs): Content<NextWorkoutBody> {
        val c = Ctx(i) ?: return Content.NoSnapshot
        val body = c.nextWorkoutBody()
        return Content.Ready(body, null, body.link)
    }

    fun energy(i: ContentInputs): Content<EnergyBody> {
        val c = Ctx(i) ?: return Content.NoSnapshot
        return Content.Ready(c.energyBody(), c.footer(), Links.energy())
    }

    fun weekly(i: ContentInputs): Content<WeekBody> {
        val c = Ctx(i) ?: return Content.NoSnapshot
        return Content.Ready(c.weekBody(), null, Links.progress())
    }

    /**
     * Fatigue colour of a recovery bar: null when recovered; light below 400, moderate below 700,
     * else heavy (the boundary goes to the higher level).
     */
    fun fatigueColour(loadMilli: Int, recovered: Boolean): MetricColour? = when {
        recovered -> null
        loadMilli < 400 -> MetricColour.FATIGUE_LIGHT
        loadMilli < 700 -> MetricColour.FATIGUE_MODERATE
        else -> MetricColour.FATIGUE_HEAVY
    }

    private fun fatigueText(colour: MetricColour) = when (colour) {
        MetricColour.FATIGUE_LIGHT -> TextRes.FATIGUE_LIGHT
        MetricColour.FATIGUE_MODERATE -> TextRes.FATIGUE_MODERATE
        else -> TextRes.FATIGUE_HEAVY
    }

    fun recovery(i: ContentInputs): Content<RecoveryBody> {
        val c = Ctx(i) ?: return Content.NoSnapshot
        val top = c.s.training.recovery.sortedByDescending { it.loadMilli }.take(MAX_RECOVERY_ROWS)
        val levels = top.map { fatigueColour(it.loadMilli, it.recovered) }
        val rows = top.zip(levels).map { (g, level) ->
            RecoveryRow(g.group, g.loadMilli / 1000f, g.recovered, level ?: MetricColour.TRAINING)
        }
        val rowDesc = if (rows.isEmpty()) {
            listOf(t(TextRes.NO_RECOVERY))
        } else {
            rows.zip(levels).flatMap { (r, level) ->
                if (level == null) {
                    listOf(value(r.group), t(TextRes.RECOVERED))
                } else {
                    listOf(value(r.group), t(fatigueText(level)), t(TextRes.LOAD_PERCENT, percent(r.loadFraction)))
                }
            }
        }
        val desc = listOf(t(TextRes.LABEL_RECOVERY)) + rowDesc + t(TextRes.ESTIMATED_RECOVERY)
        val body = RecoveryBody(rows, if (rows.isEmpty()) t(TextRes.NO_RECOVERY) else null, MetricColour.TRAINING, desc)
        return Content.Ready(body, Footer.ESTIMATE, Links.recovery())
    }

    fun sleep(i: ContentInputs): Content<SleepBody> {
        val c = Ctx(i) ?: return Content.NoSnapshot
        val sl = if (c.hasValues) c.s.health?.sleep else null
        val asleep = Format.duration(sl?.asleepMinutes)
        val score = Format.count(sl?.score, c.locale)
        val bars = listOf(
            SleepBar(t(TextRes.LABEL_DEEP), Format.duration(sl?.deepMinutes), sl?.deepMinutes),
            SleepBar(t(TextRes.LABEL_REM), Format.duration(sl?.remMinutes), sl?.remMinutes),
            SleepBar(t(TextRes.LABEL_CORE), Format.duration(sl?.coreMinutes), sl?.coreMinutes),
        )
        val message = if (c.hs == HealthState.NOT_CONNECTED) t(TextRes.CONNECT_HEALTH) else null
        val note = c.staleNote(asleep != Format.MISSING)
        val desc = describe(t(TextRes.LABEL_SLEEP), asleep, note, message) +
            describe(t(TextRes.LABEL_SLEEP_SCORE), score, null, null) +
            bars.flatMap { describe(it.label, it.value, null, null) }
        return Content.Ready(SleepBody(asleep, score, bars, MetricColour.SLEEP, note, message, desc), c.footer(), Links.sleep())
    }

    fun healthOverview(i: ContentInputs): Content<StatsBody> {
        val c = Ctx(i) ?: return Content.NoSnapshot
        val stats = listOf(
            c.energyStat(),
            c.healthStat(TextRes.LABEL_SLEEP, MetricColour.SLEEP) { Format.duration(it.sleep?.asleepMinutes) },
            restingStat(c), hrvStat(c), stepsStat(c), kcalStat(c), weightStat(c),
        )
        return Content.Ready(statsBody(stats), c.footer(), Links.health())
    }

    fun volume(i: ContentInputs): Content<StatsBody> {
        val c = Ctx(i) ?: return Content.NoSnapshot
        return Content.Ready(statsBody(listOf(volumeStat(c))), null, Links.progress())
    }

    fun streak(i: ContentInputs): Content<StatsBody> {
        val c = Ctx(i) ?: return Content.NoSnapshot
        return Content.Ready(statsBody(listOf(streakStat(c))), null, Links.progress())
    }

    fun activity(i: ContentInputs): Content<StatsBody> {
        val c = Ctx(i) ?: return Content.NoSnapshot
        return Content.Ready(statsBody(listOf(stepsStat(c), kcalStat(c))), c.footer(), Links.activity())
    }

    fun heart(i: ContentInputs): Content<StatsBody> {
        val c = Ctx(i) ?: return Content.NoSnapshot
        return Content.Ready(statsBody(listOf(restingStat(c), hrvStat(c))), c.footer(), Links.heart())
    }

    fun body(i: ContentInputs): Content<StatsBody> {
        val c = Ctx(i) ?: return Content.NoSnapshot
        return Content.Ready(statsBody(listOf(weightStat(c))), c.footer(), Links.body())
    }

    fun metric(i: ContentInputs, metric: Metric): Content<StatsBody> {
        val c = Ctx(i) ?: return Content.NoSnapshot
        val (stat, link, health) = when (metric) {
            Metric.ENERGY -> Triple(c.energyStat(), Links.energy(), true)
            Metric.SLEEP -> Triple(
                c.healthStat(TextRes.LABEL_SLEEP, MetricColour.SLEEP) { Format.duration(it.sleep?.asleepMinutes) },
                Links.sleep(), true,
            )
            Metric.STEPS -> Triple(stepsStat(c), Links.activity(), true)
            Metric.ACTIVE_KCAL -> Triple(kcalStat(c), Links.activity(), true)
            Metric.RESTING_HR -> Triple(restingStat(c), Links.heart(), true)
            Metric.HRV -> Triple(hrvStat(c), Links.heart(), true)
            Metric.WEIGHT -> Triple(weightStat(c), Links.body(), true)
            Metric.VOLUME -> Triple(volumeStat(c), Links.progress(), false)
            Metric.STREAK -> Triple(streakStat(c), Links.progress(), false)
            Metric.WORKOUTS_WEEK -> Triple(workoutsWeekStat(c), Links.progress(), false)
        }
        return Content.Ready(statsBody(listOf(stat)), if (health) c.footer() else null, link)
    }

    // ---- stats -------------------------------------------------------------------------------

    private fun stepsStat(c: Ctx) =
        c.healthStat(TextRes.LABEL_STEPS, MetricColour.ACTIVITY) { Format.count(it.activity?.steps, c.locale) }

    private fun kcalStat(c: Ctx) =
        c.healthStat(TextRes.LABEL_ACTIVE_KCAL, MetricColour.ACTIVITY) { Format.count(it.activity?.activeKcal, c.locale) }

    private fun restingStat(c: Ctx) =
        c.healthStat(TextRes.LABEL_RESTING_HR, MetricColour.HEART) { Format.count(it.heart?.restingBpm, c.locale) }
            .withUnit(t(TextRes.UNIT_BPM))

    private fun hrvStat(c: Ctx) =
        c.healthStat(TextRes.LABEL_HRV, MetricColour.HEART) { Format.count(it.heart?.hrvMs, c.locale) }
            .withUnit(t(TextRes.UNIT_MS))

    private fun weightStat(c: Ctx): Stat {
        val stat = c.healthStat(TextRes.LABEL_WEIGHT, MetricColour.BODY) {
            Format.weight(it.body?.weightKg, c.s.load, c.locale)
        }
        val date = if (c.hasValues) c.s.health?.body?.measuredDate else null
        if (date == null || stat.value == Format.MISSING) return stat
        val detail = value(DateTimeFormatter.ofPattern("MMM d", c.locale).format(date))
        return stat.copy(detail = detail, contentDescription = stat.contentDescription + detail)
    }

    private fun volumeStat(c: Ctx) = c.weekStat(TextRes.LABEL_VOLUME, MetricColour.TRAINING) {
        Format.volume(it.volume, c.s.load, c.locale)
    }

    private fun streakStat(c: Ctx) = c.weekStat(TextRes.LABEL_STREAK, MetricColour.TRAINING) {
        Format.count(it.streakWeeks, c.locale)
    }

    private fun workoutsWeekStat(c: Ctx) = c.weekStat(TextRes.LABEL_WORKOUTS_WEEK, MetricColour.TRAINING) {
        Format.count(it.workoutsDone, c.locale)
    }

    private fun statsBody(stats: List<Stat>) = StatsBody(stats, stats.flatMap { it.contentDescription })

    /** Sets the unit and speaks it after the value ("54", "bpm"). */
    private fun Stat.withUnit(unit: Text): Stat {
        val at = contentDescription.indexOf(value(value))
        val spoken = if (at < 0) contentDescription else contentDescription.toMutableList().apply { add(at + 1, unit) }
        return copy(unit = unit, contentDescription = spoken)
    }

    private fun percent(f: Float) = "${(f * 100).toInt()}%"

    private fun describe(label: Text, value: String, note: Text?, message: Text?): List<Text> = when {
        message != null -> listOf(label, message)
        value == Format.MISSING -> listOf(label, t(TextRes.NOT_AVAILABLE))
        else -> listOfNotNull(label, value(value), note)
    }

    private fun stat(label: Text, value: String, colour: MetricColour, note: Text?, message: Text?) =
        Stat(label, value, colour, note, message, describe(label, value, note, message))

    // ---- per-render context ------------------------------------------------------------------

    private class Ctx private constructor(val s: Snapshot, val i: ContentInputs) {
        val locale: Locale get() = i.locale
        val hs = healthState(s, i.now)

        /** Health values may be shown (connected and not expired). */
        val hasValues get() = hs == HealthState.FRESH || hs == HealthState.STALE
        val weekCurrent = weekCurrent(s, i.now, i.zone)

        fun footer(): Footer? = if (hs == HealthState.EXPIRED) Footer.UPDATE else null

        fun staleNote(shown: Boolean): Text? =
            if (hs == HealthState.STALE && shown) {
                t(TextRes.AS_OF, Format.clock(s.generatedAt, i.zone, s.uses24h))
            } else {
                null
            }

        fun healthStat(label: TextRes, colour: MetricColour, pick: (Health) -> String?): Stat {
            val v = if (hasValues) s.health?.let(pick) ?: Format.MISSING else Format.MISSING
            val message = if (hs == HealthState.NOT_CONNECTED) t(TextRes.CONNECT_HEALTH) else null
            return stat(t(label), v, colour, staleNote(v != Format.MISSING), message)
        }

        fun weekStat(label: TextRes, colour: MetricColour, pick: (Week) -> String?): Stat {
            val v = if (weekCurrent) pick(s.training.week) ?: Format.MISSING else Format.MISSING
            return stat(t(label), v, colour, null, null)
        }

        fun energyStat(): Stat {
            val e = energyBody()
            return Stat(
                t(TextRes.LABEL_ENERGY), e.score, MetricColour.ENERGY, e.learning ?: e.staleNote, e.message,
                e.contentDescription,
            )
        }

        fun energyBody(): EnergyBody {
            val label = t(TextRes.LABEL_ENERGY)
            val energy = if (hasValues) s.health?.energy else null
            val message = if (hs == HealthState.NOT_CONNECTED) t(TextRes.CONNECT_HEALTH) else null
            val stale = hs == HealthState.STALE
            return when (energy) {
                is Energy.Scored -> {
                    val word = when (energy.band) {
                        Band.GOOD -> t(TextRes.BAND_GOOD)
                        Band.FAIR -> t(TextRes.BAND_FAIR)
                        Band.LOW -> t(TextRes.BAND_LOW)
                    }
                    val asOf = Format.clock(energy.asOf, i.zone, s.uses24h)
                    val tag = if (energy.band == Band.LOW) MetricColour.AMBER else MetricColour.ENERGY
                    EnergyBody(
                        Format.count(energy.score, locale), energy.band, word, MetricColour.ENERGY, tag,
                        asOf, null, if (stale) t(TextRes.AS_OF, asOf) else null, stale, null,
                        listOf(label, value(Format.count(energy.score, locale)), word, t(TextRes.AS_OF, asOf)),
                    )
                }
                is Energy.Learning -> {
                    val learning = if (energy.daysLeft == 1) {
                        t(TextRes.DAY_TO_LEARN)
                    } else {
                        t(TextRes.DAYS_TO_LEARN, energy.daysLeft.toString())
                    }
                    EnergyBody(
                        Format.MISSING, null, null, MetricColour.ENERGY, MetricColour.ENERGY,
                        null, learning, null, stale, null, listOf(label, learning),
                    )
                }
                null -> EnergyBody(
                    Format.MISSING, null, null, MetricColour.ENERGY, MetricColour.ENERGY, null, null, null, stale,
                    message, describe(label, Format.MISSING, null, message),
                )
            }
        }

        fun weekBody(): WeekBody {
            val w = s.training.week
            val label = t(TextRes.LABEL_WEEKLY)
            if (!weekCurrent) {
                val dash = value(Format.MISSING)
                return WeekBody(
                    null, null, dash, Format.MISSING, MetricColour.TRAINING,
                    listOf(label, t(TextRes.NOT_AVAILABLE)),
                )
            }
            val summary = if (w.target != null) {
                t(TextRes.WEEK_OF_TARGET, Format.count(w.workoutsDone, locale), Format.count(w.target, locale))
            } else {
                t(TextRes.WEEK_DONE, Format.count(w.workoutsDone, locale))
            }
            val today: LocalDate = i.now.atZone(i.zone).toLocalDate()
            val time = Format.duration(w.trainingMinutes)
            return WeekBody(
                w.dayCounts, ChronoUnit.DAYS.between(w.weekStart, today).toInt(), summary, time,
                MetricColour.TRAINING, listOf(label, summary, t(TextRes.LABEL_TRAINING_TIME), value(time)),
            )
        }

        fun nextWorkoutBody(): NextWorkoutBody {
            val active = s.training.activeSession
            val next = s.training.nextWorkout
            val label = if (active != null) t(TextRes.RESUME) else t(TextRes.LABEL_NEXT_WORKOUT)
            val link = when {
                active != null -> Links.active()
                next != null -> Links.next(next.planUuid)
                else -> Links.train()
            }
            // While a session runs, show only it: never mix in another workout's details.
            val shown = if (active == null) next else null
            val title = active?.title ?: next?.workoutTitle
            val position = shown?.let { t(TextRes.POSITION_OF, it.position.toString(), it.roundLength.toString()) }
            val counts = shown?.let { t(TextRes.EXERCISES_SETS, it.exerciseCount.toString(), it.setCount.toString()) }
            val message = if (title == null) t(TextRes.CHOOSE_PROGRAM) else null
            val desc = listOfNotNull(label, title?.let(::value), position, counts, message)
            return NextWorkoutBody(
                active != null, label, title, shown?.programTitle, position, counts,
                shown?.muscleGroups?.takeIf { it.isNotEmpty() }?.joinToString(", "),
                message, MetricColour.TRAINING, link, desc,
            )
        }

        companion object {
            operator fun invoke(i: ContentInputs): Ctx? = i.snapshot?.let { Ctx(it, i) }
        }
    }
}
