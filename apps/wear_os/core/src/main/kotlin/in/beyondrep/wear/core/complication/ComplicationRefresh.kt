package `in`.beyondrep.wear.core.complication

import java.time.Duration
import java.time.Instant
import java.time.ZoneId

/** When complications and Tiles need new content by themselves: at local midnight, when health values expire. */
object ComplicationRefresh {
    /** Milliseconds from [now] to the next local midnight in [zone] (a full day when [now] is midnight). */
    fun millisUntilNextMidnight(now: Instant, zone: ZoneId): Long {
        val next = now.atZone(zone).toLocalDate().plusDays(1).atStartOfDay(zone).toInstant()
        return Duration.between(now, next).toMillis()
    }
}
