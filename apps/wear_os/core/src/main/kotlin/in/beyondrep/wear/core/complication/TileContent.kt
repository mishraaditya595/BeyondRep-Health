package `in`.beyondrep.wear.core.complication

import `in`.beyondrep.wear.core.glance.GlanceState
import `in`.beyondrep.wear.core.glance.LocalDay
import `in`.beyondrep.wear.core.store.PassiveToday
import java.time.Instant
import java.time.ZoneId

/** Today Tile: Next workout or Resume, Energy and last night's sleep, plus the watch's latest heart rate. */
data class TodayTile(
    /** The `next_workout` complication content. */
    val next: ComplicationContent,
    val energy: ComplicationContent,
    val sleep: ComplicationContent,
    /** "72 bpm at 9:41 AM": the watch's latest passive reading, never labelled resting; null when there is none today. */
    val heartNow: String?,
    val link: WatchLink = WatchLink.HOME,
)

/** Training Tile: this week's dots, done of target, training time, volume and streak; "—" when missing. */
data class TrainingTile(
    /** This week's `day_counts`, Sunday first; null when the week is missing or over. */
    val dots: List<Int>?,
    val doneOfTarget: String,
    val trainingTime: String,
    val volume: String,
    val streak: String,
    val link: WatchLink = WatchLink.TRAIN,
)

/** Recovery Tile: up to 6 groups as stored (empty when there are none for today). */
data class RecoveryTile(
    val groups: List<ComplicationSnapshot.Group>,
    val footer: String = WatchWidgetStrings.english(WatchWidgetText.ESTIMATED_RECOVERY),
    val link: WatchLink = WatchLink.RECOVERY,
)

/**
 * Consistency Tile: the week streak, this week's dots and today's steps as a number (the phone has
 * no steps goal). The contract carries only this week's `day_counts` (Sunday to Saturday), so the
 * dots are this week's days, the same as the Training Tile, not a rolling 7 days.
 */
data class ConsistencyTile(
    val streak: String,
    val dots: List<Int>?,
    val steps: String,
    val link: WatchLink = WatchLink.TRAIN,
)

/** The four Wear Tiles' content, by the same rules as the complications (`WatchWidgetContent`). */
object TileContent {
    private const val MISSING = GlanceState.MISSING

    private fun localToday(now: Instant, zone: ZoneId) = LocalDay.string(LocalDay.date(now, zone))

    fun today(s: ComplicationSnapshot?, passive: PassiveToday?, now: Instant, zone: ZoneId): TodayTile {
        val heart = passive?.takeIf { s != null && it.accountKey == s.accountKey && it.localDate == localToday(now, zone) }
        val bpm = heart?.bpm
        val at = heart?.bpmAtMs
        val heartNow = if (s != null && bpm != null && at != null) {
            WatchWidgetStrings.text(
                WatchWidgetText.HEART_NOW, bpm.toString(),
                WatchWidgetContent.clock(Instant.ofEpochMilli(at), zone, s.uses24h),
            )
        } else {
            null
        }
        return TodayTile(
            WatchWidgetContent.content(WatchWidgetKind.NEXT_WORKOUT, s, now, zone),
            WatchWidgetContent.content(WatchWidgetKind.ENERGY, s, now, zone),
            WatchWidgetContent.content(WatchWidgetKind.SLEEP, s, now, zone),
            heartNow,
        )
    }

    /** [unit] is the binding's load unit (`kg` or `lb`), the unit the phone sent `volume` in. */
    fun training(s: ComplicationSnapshot?, unit: String, now: Instant, zone: ZoneId): TrainingTile {
        val week = WatchWidgetContent.currentWeek(s, localToday(now, zone))
            ?: return TrainingTile(null, MISSING, MISSING, MISSING, MISSING)
        val done = week.workoutsDone.toString()
        val target = week.target
        return TrainingTile(
            dots = week.dayCounts,
            doneOfTarget = if (target == null) {
                WatchWidgetStrings.text(WatchWidgetText.WEEK_DONE, done)
            } else {
                WatchWidgetStrings.text(WatchWidgetText.WEEK_OF_TARGET, done, target.toString())
            },
            trainingTime = week.trainingMinutes?.let(GlanceState::sleepText) ?: MISSING,
            volume = week.volume?.let { "${WatchWidgetContent.count(it)} ${if (unit == "lb") "lb" else "kg"}" } ?: MISSING,
            streak = week.streakWeeks?.toString() ?: MISSING,
        )
    }

    fun recovery(s: ComplicationSnapshot?, now: Instant, zone: ZoneId): RecoveryTile {
        val training = s?.training?.takeIf { it.localDate == localToday(now, zone) }
        return RecoveryTile(training?.recovery?.take(6) ?: emptyList())
    }

    fun consistency(s: ComplicationSnapshot?, now: Instant, zone: ZoneId): ConsistencyTile {
        val today = localToday(now, zone)
        val week = WatchWidgetContent.currentWeek(s, today)
        val steps = s?.takeIf { it.localDate == today }?.health?.steps
        return ConsistencyTile(
            streak = week?.streakWeeks?.toString() ?: MISSING,
            dots = week?.dayCounts,
            steps = steps?.let { WatchWidgetContent.count(it.toLong()) } ?: MISSING,
        )
    }
}
