package `in`.beyondrep.wear.complication

import `in`.beyondrep.wear.core.complication.ComplicationSnapshot
import `in`.beyondrep.wear.core.contracts.WatchTimestamp
import java.time.DayOfWeek
import java.time.Instant
import java.time.ZoneId
import java.time.temporal.TemporalAdjusters

/**
 * Synthetic values for the watch face editor's previews (`getPreviewData`), the same as the
 * `full_day` golden case, dated today so every kind shows a value. Never read from the journal.
 */
object ComplicationPreview {
    fun snapshot(now: Instant, zone: ZoneId): ComplicationSnapshot {
        val day = now.atZone(zone).toLocalDate()
        val today = day.toString()
        val sunday = day.with(TemporalAdjusters.previousOrSame(DayOfWeek.SUNDAY)).toString()
        return ComplicationSnapshot(
            version = ComplicationSnapshot.CURRENT_VERSION,
            accountKey = "preview",
            localDate = today,
            expiresAtUtc = WatchTimestamp.format(day.plusDays(1).atStartOfDay(zone).toInstant()),
            uses24h = false,
            health = ComplicationSnapshot.Health(
                asOfUtc = null, energyScore = 72, energyBand = "good", asleepMinutes = 435, sleepScore = 82,
                restingHrBpm = 54, hrvMs = 62, steps = 6400, activeKcal = 320,
            ),
            today = ComplicationSnapshot.Today(today, "Upper A", 6, 18),
            training = ComplicationSnapshot.Training(
                localDate = today,
                week = ComplicationSnapshot.Week(sunday, 3, 4, listOf(1, 0, 1, 1, 0, 0, 0), 150, 18_500, 5),
                recovery = listOf(
                    ComplicationSnapshot.Group("Chest", 820, false),
                    ComplicationSnapshot.Group("Back", 40, true),
                    ComplicationSnapshot.Group("Legs", 600, false),
                    ComplicationSnapshot.Group("Shoulders", 30, true),
                    ComplicationSnapshot.Group("Arms", 20, true),
                    ComplicationSnapshot.Group("Core", 10, true),
                ),
                nextPosition = 2,
                roundLength = 4,
            ),
            session = null,
        )
    }
}
