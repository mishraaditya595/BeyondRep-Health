package `in`.beyondrep.app.watch

import java.time.Duration
import java.time.Instant

/**
 * When [WatchHealthWorker] last read sleep and the week, and the `message_id` of the health
 * item right after that read (its own write, or the item as it was when nothing changed).
 * A time and an id only, never a health value.
 *
 * A read is due an hour after the last one, or at once when the item has been replaced since
 * (the phone app wrote a new snapshot without sleep), or when the clock went back.
 */
object FullReadStamp {
    private val interval: Duration = Duration.ofMinutes(60)

    fun encode(at: Instant, itemMessageId: String): String = "${at.toEpochMilli()} $itemMessageId"

    fun due(stamp: String?, currentMessageId: String?, now: Instant): Boolean {
        val parts = stamp?.trim()?.split(' ') ?: return true
        if (parts.size != 2) return true
        val at = parts[0].toLongOrNull()?.let(Instant::ofEpochMilli) ?: return true
        if (parts[1] != currentMessageId) return true
        if (at.isAfter(now)) return true
        return Duration.between(at, now) >= interval
    }

    /**
     * The stamp after the worker's own write changed the item's id from [fromId] to [toId]
     * without a sleep read, so its own steps refresh does not count as the app replacing it.
     * Null when the stamp is for another item.
     */
    fun carry(stamp: String?, fromId: String, toId: String): String? {
        val parts = stamp?.trim()?.split(' ') ?: return null
        if (parts.size != 2 || parts[1] != fromId) return null
        val at = parts[0].toLongOrNull() ?: return null
        return "$at $toId"
    }
}
