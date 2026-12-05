package `in`.beyondrep.wear.complication

import `in`.beyondrep.wear.app.WatchGraph
import `in`.beyondrep.wear.core.complication.ComplicationSnapshot
import `in`.beyondrep.wear.core.contracts.WatchMessageBody
import `in`.beyondrep.wear.core.glance.LocalDay
import `in`.beyondrep.wear.core.store.PassiveToday
import kotlinx.coroutines.withContext
import java.time.Instant
import java.time.ZoneId

/** What complications and Tiles read: the snapshot, today's passive row and the binding's load unit. */
data class ComplicationInputs(val snapshot: ComplicationSnapshot, val passive: PassiveToday?, val unit: String)

/**
 * The inputs for [now] in [zone], read on the journal thread; null when no account is bound. It
 * throws when the journal cannot be opened (before the first unlock); callers show no data then.
 */
suspend fun WatchGraph.complicationInputs(now: Instant, zone: ZoneId, uses24h: Boolean): ComplicationInputs? =
    withContext(dispatcher) {
        val binding = journal.binding() ?: return@withContext null
        val key = binding.accountKey
        val today = LocalDay.string(LocalDay.date(now, zone))
        val passive = journal.passiveToday(key, today)
        val snapshot = ComplicationSnapshot.make(
            key,
            (journal.health(key, today)?.body as? WatchMessageBody.HealthSnapshot)?.raw,
            (journal.plans(key)?.body as? WatchMessageBody.PlansSnapshot)?.raw,
            passive,
            journal.complicationSession(key),
            now, zone, uses24h,
        )
        ComplicationInputs(snapshot, passive, binding.unit)
    }

suspend fun WatchGraph.complicationSnapshot(now: Instant, zone: ZoneId, uses24h: Boolean): ComplicationSnapshot? =
    complicationInputs(now, zone, uses24h)?.snapshot
