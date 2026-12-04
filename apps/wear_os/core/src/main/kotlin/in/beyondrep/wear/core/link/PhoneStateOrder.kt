package `in`.beyondrep.wear.core.link

import `in`.beyondrep.wear.core.contracts.WatchMessage
import `in`.beyondrep.wear.core.contracts.WatchMessageBody
import `in`.beyondrep.wear.core.contracts.WatchTimestamp
import kotlinx.serialization.json.JsonPrimitive

/** Durable follower ordering: revision first, owner send time for equal revisions, terminal never reopens. */
object PhoneStateOrder {
    fun accepts(previous: WatchMessage?, incoming: WatchMessage): Boolean {
        val next = incoming.body as? WatchMessageBody.SessionState ?: return false
        if (value(next, "owner") != "phone") return false
        if (previous == null) return true
        val old = previous.body as? WatchMessageBody.SessionState ?: return false
        if (previous.accountKey != incoming.accountKey || previous.messageId.equals(incoming.messageId, true)) return false
        if (!old.sessionId.equals(next.sessionId, true)) {
            val oldStart = WatchTimestamp.milliseconds(value(old, "started_at_utc") ?: "") ?: return false
            val nextStart = WatchTimestamp.milliseconds(value(next, "started_at_utc") ?: "") ?: return false
            return nextStart > oldStart
        }
        if (value(old, "status") == "ended") return false
        val a = value(old, "last_sequence")?.toLongOrNull() ?: return false
        val b = value(next, "last_sequence")?.toLongOrNull() ?: return false
        if (b < a) return false
        if (value(next, "status") == "ended") return true
        if (b > a) return true
        val oldTime = WatchTimestamp.milliseconds(previous.sentAtUtc) ?: return false
        val nextTime = WatchTimestamp.milliseconds(incoming.sentAtUtc) ?: return false
        return nextTime > oldTime
    }

    fun value(state: WatchMessageBody.SessionState, key: String): String? =
        (state.raw[key] as? JsonPrimitive)?.content
}
