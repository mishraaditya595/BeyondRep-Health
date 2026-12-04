package `in`.beyondrep.app.widgets

import java.time.Instant
import java.time.LocalDate

// Pure data model of contracts/widget_snapshot/v1. No Android, Glance or R types, so the
// JVM harness can compile it. A missing value is null (an absent key), never 0.

enum class LoadUnit { KG, LB }

enum class Band { GOOD, FAIR, LOW }

data class Snapshot(
    val accountKey: String,
    val generatedAt: Instant,
    val localDate: LocalDate,
    val expiresAt: Instant,
    val load: LoadUnit,
    val uses24h: Boolean,
    val training: Training,
    val health: Health?,
)

data class Training(
    val activeSession: ActiveSession?,
    val nextWorkout: NextWorkout?,
    val week: Week,
    val recovery: List<RecoveryGroup>,
    val latestWorkout: LatestWorkout?,
)

/** [source] is "phone" or "watch"; [kind] is "strength" or "activity". */
data class ActiveSession(
    val source: String,
    val kind: String,
    val title: String,
    val startedAt: Instant,
    val paused: Boolean,
)

data class NextWorkout(
    val programUuid: String,
    val planUuid: String,
    val programTitle: String,
    val workoutTitle: String,
    val position: Int,
    val roundLength: Int,
    val exerciseCount: Int,
    val setCount: Int,
    val muscleGroups: List<String>,
)

data class Week(
    val weekStart: LocalDate,
    val workoutsDone: Int,
    val target: Int?,
    val dayCounts: List<Int>,
    val trainingMinutes: Int,
    val volume: Long?,
    val streakWeeks: Int,
)

data class RecoveryGroup(
    val group: String,
    val loadMilli: Int,
    val recovered: Boolean,
)

data class LatestWorkout(
    val title: String,
    val finishedLocalDate: LocalDate,
    val durationMinutes: Int,
    val setCount: Int,
)

data class Health(
    val stale: Boolean,
    val energy: Energy?,
    val sleep: Sleep?,
    val heart: Heart?,
    val activity: Activity?,
    val body: Body?,
)

sealed interface Energy {
    data class Scored(
        val score: Int,
        val band: Band,
        val headline: String,
        val asOf: Instant,
    ) : Energy

    data class Learning(val daysLeft: Int) : Energy
}

/** [asleepMinutes] is required by the schema; the other values may be absent. */
data class Sleep(
    val asleepMinutes: Int,
    val score: Int?,
    val deepMinutes: Int?,
    val remMinutes: Int?,
    val coreMinutes: Int?,
)

data class Heart(val restingBpm: Int?, val hrvMs: Int?)

data class Activity(val steps: Int?, val activeKcal: Int?)

data class Body(val weightKg: Double, val measuredDate: LocalDate)
