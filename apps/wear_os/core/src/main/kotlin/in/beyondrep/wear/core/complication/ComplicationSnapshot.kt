package `in`.beyondrep.wear.core.complication

import `in`.beyondrep.wear.core.contracts.WatchTimestamp
import `in`.beyondrep.wear.core.glance.HealthJson
import `in`.beyondrep.wear.core.glance.LocalDay
import `in`.beyondrep.wear.core.store.PassiveToday
import `in`.beyondrep.wear.core.store.SessionLine
import `in`.beyondrep.wear.core.store.StepsBaseline
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import java.time.Instant
import java.time.ZoneId

/**
 * What the Wear complications and Tiles read, built from the journal on each request (port of
 * ComplicationSnapshot.swift). It is kept in memory only and never written. Missing values are
 * null, never 0. Phone health counts only for today's local date; the watch's own passive steps
 * only for today and the bound account. Sleep, resting HR and HRV come from the phone only; steps
 * merge phone and watch as [mergedSteps] says.
 */
data class ComplicationSnapshot(
    val version: Int,
    val accountKey: String,
    /** The local date the health values are for. */
    val localDate: String,
    /** The next local midnight after building, as `yyyy-MM-ddTHH:mm:ssZ`. */
    val expiresAtUtc: String,
    val uses24h: Boolean,
    val health: Health?,
    val today: Today?,
    val training: Training?,
    val session: SessionLine?,
) {
    data class Health(
        val asOfUtc: String?,
        val energyScore: Int?,
        val energyBand: String?,
        val asleepMinutes: Int?,
        /** The phone's sleep score; only with the phone's sleep minutes. */
        val sleepScore: Int?,
        val restingHrBpm: Int?,
        val hrvMs: Int?,
        val steps: Int?,
        val activeKcal: Int?,
    ) {
        val hasValue: Boolean
            get() = energyScore != null || asleepMinutes != null || restingHrBpm != null || hrvMs != null ||
                steps != null || activeKcal != null
    }

    /** The phone's workout for a local date (`plans_snapshot.today`). */
    data class Today(
        val localDate: String,
        val title: String,
        /** Counts of the matching `plans[]` entry; null when it is not listed. */
        val exerciseCount: Int?,
        val setCount: Int?,
    )

    /**
     * `training.week`. Sunday first. Unlike Swift it also keeps the minutes, volume (in the
     * account's load unit) and streak, which only the Wear Training and Consistency Tiles show.
     */
    data class Week(
        val weekStartLocalDate: String,
        val workoutsDone: Int,
        val target: Int?,
        val dayCounts: List<Int>,
        val trainingMinutes: Int?,
        val volume: Long?,
        val streakWeeks: Int?,
    )

    data class Group(val group: String, val loadMilli: Int, val recovered: Boolean)

    /** `plans_snapshot.training` (no health values). */
    data class Training(
        val localDate: String,
        val week: Week?,
        val recovery: List<Group>,
        val nextPosition: Int?,
        val roundLength: Int?,
    )

    companion object {
        const val CURRENT_VERSION = 1

        /**
         * The snapshot for [now] in [zone]. [health] and [plans] are the raw `health_snapshot` and
         * `plans_snapshot` bodies the journal keeps (already validated, `training` included);
         * [passive] is the watch's `passive_today` row with its steps baseline.
         */
        fun make(
            accountKey: String, health: JsonObject?, plans: JsonObject?, passive: PassiveToday?, session: SessionLine?,
            now: Instant, zone: ZoneId, uses24h: Boolean,
        ): ComplicationSnapshot {
            val today = LocalDay.string(LocalDay.date(now, zone))
            val phone = health?.takeIf { HealthJson.string(it["local_date"]) == today }
            val device = passive?.takeIf { it.localDate == today && it.accountKey == accountKey }
            val readiness = HealthJson.obj(phone?.get("readiness"))
            val sleep = HealthJson.obj(phone?.get("sleep"))
            val asleep = HealthJson.int(sleep?.get("asleep_minutes"))
            val phoneSteps = HealthJson.int(phone?.get("steps"))
            val asOfUtc = HealthJson.string(phone?.get("as_of_utc"))
            val steps = mergedSteps(phoneSteps, device?.steps, device?.stepsBaseline?.takeIf { it.phoneAsOfUtc == asOfUtc })
            val values = Health(
                asOfUtc = asOfUtc,
                energyScore = HealthJson.int(readiness?.get("score")),
                energyBand = HealthJson.string(readiness?.get("band")),
                asleepMinutes = asleep,
                sleepScore = if (asleep == null) null else HealthJson.int(sleep?.get("score")),
                restingHrBpm = HealthJson.int(phone?.get("resting_hr_bpm")),
                hrvMs = HealthJson.int(phone?.get("hrv_ms")),
                steps = steps,
                activeKcal = HealthJson.int(phone?.get("active_energy_kcal")),
            )
            val midnight = LocalDay.date(now, zone).plusDays(1).atStartOfDay(zone).toInstant()
            return ComplicationSnapshot(
                CURRENT_VERSION, accountKey, today, WatchTimestamp.format(midnight), uses24h,
                values.takeIf { it.hasValue }, todayEntry(plans), trainingEntry(HealthJson.obj(plans?.get("training"))),
                session,
            )
        }

        /**
         * The phone's count only moves when the phone app runs, and the watch's own total misses the
         * phone's steps, so the larger of the two can stay frozen for hours. With a [baseline] (the
         * watch's total when this phone count arrived) the watch's steps since then are added to the
         * phone's count; never less than either. Without one, the larger of phone and watch.
         */
        private fun mergedSteps(phone: Int?, watch: Int?, baseline: StepsBaseline?): Int? {
            if (phone == null || watch == null || baseline == null) return listOfNotNull(phone, watch).maxOrNull()
            return maxOf(watch, phone + maxOf(0, watch - baseline.steps))
        }

        private fun todayEntry(plans: JsonObject?): Today? {
            val raw = HealthJson.obj(plans?.get("today")) ?: return null
            val localDate = HealthJson.string(raw["local_date"]) ?: return null
            val title = HealthJson.string(raw["label"]) ?: return null
            val planId = HealthJson.string(raw["plan_id"])
            val plan = HealthJson.objects(plans?.get("plans")).firstOrNull { HealthJson.string(it["plan_id"]) == planId }
            val exercises = HealthJson.objects(plan?.get("exercises"))
            return Today(
                localDate, title,
                plan?.let { exercises.size },
                plan?.let { exercises.sumOf { e -> (e["sets"] as? JsonArray)?.size ?: 0 } },
            )
        }

        private fun trainingEntry(raw: JsonObject?): Training? {
            raw ?: return null
            val localDate = HealthJson.string(raw["local_date"]) ?: return null
            val w = HealthJson.obj(raw["week"])
            val start = HealthJson.string(w?.get("week_start_local_date"))
            val done = HealthJson.int(w?.get("workouts_done"))
            val week = if (w != null && start != null && done != null) {
                Week(
                    start, done, HealthJson.int(w["target"]),
                    (w["day_counts"] as? JsonArray)?.mapNotNull { HealthJson.int(it) } ?: emptyList(),
                    HealthJson.int(w["training_minutes"]),
                    (w["volume"] as? JsonPrimitive)?.takeIf { !it.isString }?.content?.toBigDecimalOrNull()?.toLong(),
                    HealthJson.int(w["streak_weeks"]),
                )
            } else {
                null
            }
            val recovery = HealthJson.objects(raw["recovery"]).mapNotNull { g ->
                val name = HealthJson.string(g["group"]) ?: return@mapNotNull null
                val load = HealthJson.int(g["load_milli"]) ?: return@mapNotNull null
                val recovered = (g["recovered"] as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull
                    ?: return@mapNotNull null
                Group(name, load, recovered)
            }
            return Training(localDate, week, recovery, HealthJson.int(raw["next_position"]), HealthJson.int(raw["round_length"]))
        }
    }
}
