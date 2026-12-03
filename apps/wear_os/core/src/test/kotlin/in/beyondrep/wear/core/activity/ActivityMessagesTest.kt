package `in`.beyondrep.wear.core.activity

import `in`.beyondrep.wear.core.contracts.WatchMessage
import `in`.beyondrep.wear.core.contracts.WatchMessageBody
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertFailsWith
import kotlin.test.assertFalse
import kotlin.test.assertIs

class ActivityMessagesTest {
    private val account = "0123456789abcdef".repeat(4)
    private val id = "aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa"
    private val messageId = "bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb"
    private val start = ActivitySession.start(ActivityKind.RUN, false, 1_000)

    @Test
    fun liveAndCompletionUseExistingStrictContracts() {
        val measured = start.measure(100, 5, 7_000)
        val live = ActivityMessages.live(measured, id, "Run", account, messageId, 7_000, 2)
        val body = assertIs<WatchMessageBody.SessionState>(WatchMessage.decode(live.encode()).body).raw
        assertEquals("watch", body.getValue("owner").jsonPrimitive.content)
        assertEquals("50", body.getValue("activity").jsonObject.getValue("pace_seconds_per_km").jsonPrimitive.content)
        val paused = measured.pause(8_000)
        val pausedBody = assertIs<WatchMessageBody.SessionState>(
            ActivityMessages.live(paused, id, "Run", account, messageId, 9_000, 3).body,
        ).raw
        assertEquals("paused", pausedBody.getValue("status").jsonPrimitive.content)
        val completed = paused.finish(10_000)
        val message = ActivityMessages.completed(completed, id, "Run", account, messageId, 11_000, 4, 330)
        val payload = assertIs<WatchMessageBody.CompletedWorkout>(WatchMessage.decode(message.encode()).body).raw
        val workout = payload.getValue("workout").jsonObject
        assertEquals("beyondrep_watch", workout.getValue("origin").jsonPrimitive.content)
        assertEquals("platform_measured", workout.getValue("activity").jsonObject.getValue("distance_source").jsonPrimitive.content)
        assertFalse(payload.containsKey("healthkit_workout_uuid"))
    }

    @Test
    fun missingDistanceDoesNotBecomeZeroAndDiscardCannotComplete() {
        val live = assertIs<WatchMessageBody.SessionState>(
            ActivityMessages.live(start, id, "Run", account, messageId, 1_000, 1).body,
        ).raw
        assertFalse(live.getValue("activity").jsonObject.containsKey("distance_meters"))
        val complete = ActivityMessages.completed(start.finish(2_000), id, "Run", account, messageId, 2_000, 2, 0)
        val body = assertIs<WatchMessageBody.CompletedWorkout>(complete.body).raw
        val activity = body.getValue("workout").jsonObject.getValue("activity").jsonObject
        assertEquals(JsonNull, activity.getValue("distance_meters"))
        assertEquals(JsonNull, activity.getValue("distance_source"))
        assertEquals(JsonNull, activity.getValue("moving_seconds"))
        assertFailsWith<IllegalArgumentException> {
            ActivityMessages.completed(start.discard(2_000), id, "Run", account, messageId, 2_000, 2, 0)
        }
    }
}
