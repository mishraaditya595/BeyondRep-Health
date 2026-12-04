package `in`.beyondrep.app.widgets

import java.time.DayOfWeek
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.TemporalAdjusters

/** When widgets must re-render on their own: snapshot expiry or the Sunday week rollover. Pure. */
object RefreshTime {
    /** Earliest instant after [now] of the snapshot's expiry and the next local Sunday 00:00; null without a snapshot. */
    fun next(s: Snapshot?, now: Instant, zone: ZoneId): Instant? {
        if (s == null) return null
        val sunday = now.atZone(zone).toLocalDate()
            .with(TemporalAdjusters.next(DayOfWeek.SUNDAY))
            .atStartOfDay(zone).toInstant()
        return if (s.expiresAt.isAfter(now) && s.expiresAt.isBefore(sunday)) s.expiresAt else sunday
    }
}
