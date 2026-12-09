package `in`.beyondrep.wear.core.link

import `in`.beyondrep.wear.core.contracts.WatchMessageBody
import `in`.beyondrep.wear.core.contracts.WatchTimestamp
import kotlinx.serialization.json.JsonPrimitive
import java.time.Instant

/** The rest deadline of a followed phone workout that may still vibrate: none while paused, ended or unreadable. */
object FollowerRestDeadline {
    fun of(body: WatchMessageBody?): Instant? {
        val raw = (body as? WatchMessageBody.SessionState)?.raw ?: return null
        fun string(key: String) = (raw[key] as? JsonPrimitive)?.content
        if (string("status") == "paused" || string("status") == "ended") return null
        return string("rest_deadline_utc")?.let(WatchTimestamp::instant)
    }
}
