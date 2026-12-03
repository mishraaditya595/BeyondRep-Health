package `in`.beyondrep.wear.core.link

import `in`.beyondrep.wear.core.FixtureLoader
import `in`.beyondrep.wear.core.contracts.WatchMessage
import `in`.beyondrep.wear.core.contracts.WatchMessageBody
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlin.test.Test
import kotlin.test.assertFalse
import kotlin.test.assertTrue

class PhoneStateOrderTest {
    private val original = WatchMessage.decode(FixtureLoader.text("contracts/watch_link/v1/fixtures/valid/session_state_activity.json"))
    private fun state(at: String, revision: Int, status: String = "active", id: String = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"): WatchMessage {
        val body = original.body as WatchMessageBody.SessionState
        val raw = body.raw.toMutableMap()
        raw["last_sequence"] = JsonPrimitive(revision)
        raw["status"] = JsonPrimitive(status)
        if (status == "ended") raw["end_reason"] = JsonPrimitive("completed")
        return original.copy(messageId = id, sentAtUtc = at, body = WatchMessageBody.SessionState(body.sessionId, JsonObject(raw)))
    }

    @Test fun activityMetricsOrderWithinSameRevisionAndTerminalWins() {
        val active = state("2026-10-23T11:06:00Z", 3)
        val newer = state("2026-10-23T11:06:15Z", 3, id = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb")
        assertTrue(PhoneStateOrder.accepts(active, newer))
        assertFalse(PhoneStateOrder.accepts(newer, active))
        assertFalse(PhoneStateOrder.accepts(active, active))
        val ended = state("2026-10-23T11:06:16Z", 4, "ended", "cccccccc-cccc-4ccc-8ccc-cccccccccccc")
        assertTrue(PhoneStateOrder.accepts(newer, ended))
        assertFalse(PhoneStateOrder.accepts(ended, state("2026-10-23T11:07:00Z", 5)))
    }
}
