package `in`.beyondrep.wear.core.activity

enum class ActivityKind(val wireValue: String) {
    WALK("walk"), RUN("run"), CYCLE("cycle"), HIKE("hike"),
}

enum class ActivityPhase { ACTIVE, PAUSED, COMPLETED, DISCARDED }

/**
 * Immutable standalone activity state. The caller supplies one consistent clock and cumulative
 * recording-owner measurements; no phone measurement is merged here. Persistence and sensors
 * belong to the native runner, not to this state machine.
 */
data class ActivitySession private constructor(
    val kind: ActivityKind,
    val indoor: Boolean,
    val startedAtMillis: Long,
    val phase: ActivityPhase,
    val lastUpdatedAtMillis: Long,
    val pausedMillis: Long = 0,
    val pausedAtMillis: Long? = null,
    val endedAtMillis: Long? = null,
    val distanceMeters: Int? = null,
    val movingSeconds: Int? = null,
) {
    val heartbeatMillis: Long?
        get() = when (phase) {
            ActivityPhase.ACTIVE -> 15_000L
            ActivityPhase.PAUSED -> 30_000L
            ActivityPhase.COMPLETED, ActivityPhase.DISCARDED -> null
        }

    fun unpausedMillis(nowMillis: Long): Long {
        val effective = endedAtMillis ?: pausedAtMillis ?: maxOf(nowMillis, lastUpdatedAtMillis)
        return (effective - startedAtMillis - pausedMillis).coerceAtLeast(0)
    }

    /** Null is no new measurement. Invalid or stale sensor samples leave the prior state intact. */
    fun measure(distance: Int?, moving: Int?, atMillis: Long): ActivitySession {
        if (phase != ActivityPhase.ACTIVE || atMillis < lastUpdatedAtMillis) return this
        if (distance != null && (distance !in 0..1_000_000 || distance < (distanceMeters ?: 0))) return this
        if (moving != null && (moving !in 0..9_999_999 || moving < (movingSeconds ?: 0) ||
                moving.toLong() > unpausedMillis(atMillis) / 1000)
        ) return this
        if (distance == null && moving == null) return this
        return copy(
            lastUpdatedAtMillis = atMillis,
            distanceMeters = distance ?: distanceMeters,
            movingSeconds = moving ?: movingSeconds,
        )
    }

    fun pause(atMillis: Long): ActivitySession {
        require(phase == ActivityPhase.ACTIVE && atMillis >= lastUpdatedAtMillis)
        return copy(phase = ActivityPhase.PAUSED, pausedAtMillis = atMillis, lastUpdatedAtMillis = atMillis)
    }

    fun resume(atMillis: Long): ActivitySession {
        require(phase == ActivityPhase.PAUSED && atMillis >= lastUpdatedAtMillis)
        return copy(
            phase = ActivityPhase.ACTIVE,
            pausedMillis = pausedMillis + (atMillis - checkNotNull(pausedAtMillis)),
            pausedAtMillis = null,
            lastUpdatedAtMillis = atMillis,
        )
    }

    fun finish(atMillis: Long): ActivitySession = end(ActivityPhase.COMPLETED, atMillis)

    fun discard(atMillis: Long): ActivitySession = end(ActivityPhase.DISCARDED, atMillis)

    private fun end(target: ActivityPhase, atMillis: Long): ActivitySession {
        require(phase == ActivityPhase.ACTIVE || phase == ActivityPhase.PAUSED)
        require(atMillis >= lastUpdatedAtMillis)
        val finalPause = pausedAtMillis?.let { atMillis - it } ?: 0
        return copy(
            phase = target, pausedMillis = pausedMillis + finalPause, pausedAtMillis = null,
            endedAtMillis = atMillis, lastUpdatedAtMillis = atMillis,
        )
    }

    companion object {
        internal fun restore(
            kind: ActivityKind, indoor: Boolean, startedAtMillis: Long, phase: ActivityPhase,
            lastUpdatedAtMillis: Long, pausedMillis: Long, pausedAtMillis: Long?, endedAtMillis: Long?,
            distanceMeters: Int?, movingSeconds: Int?,
        ): ActivitySession = ActivitySession(kind, indoor, startedAtMillis, phase, lastUpdatedAtMillis,
            pausedMillis, pausedAtMillis, endedAtMillis, distanceMeters, movingSeconds)

        fun start(kind: ActivityKind, indoor: Boolean, atMillis: Long): ActivitySession {
            require(atMillis >= 0)
            require(kind != ActivityKind.HIKE || !indoor)
            return ActivitySession(kind, indoor, atMillis, ActivityPhase.ACTIVE, atMillis)
        }
    }
}
