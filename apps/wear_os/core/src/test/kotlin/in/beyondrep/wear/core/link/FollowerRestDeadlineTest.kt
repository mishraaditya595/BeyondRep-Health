package `in`.beyondrep.wear.core.link

import `in`.beyondrep.wear.core.contracts.WatchMessageBody
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.time.Instant
import kotlin.test.Test
import kotlin.test.assertEquals
import kotlin.test.assertNull

class FollowerRestDeadlineTest {
    private fun body(vararg fields: Pair<String, String>) =
        WatchMessageBody.SessionState("s1", JsonObject(fields.associate { it.first to JsonPrimitive(it.second) }))

    private val at = "2026-10-23T01:01:00.000Z"

    @Test
    fun noFollowerOrNoRestMeansNoDeadline() {
        assertNull(FollowerRestDeadline.of(null))
        assertNull(FollowerRestDeadline.of(body("status" to "active")))
    }

    @Test
    fun anActiveRestGivesItsDeadline() {
        assertEquals(Instant.parse("2026-10-23T01:01:00Z"),
            FollowerRestDeadline.of(body("status" to "active", "rest_deadline_utc" to at)))
    }

    @Test
    fun aPausedOrEndedWorkoutGivesNoDeadline() {
        assertNull(FollowerRestDeadline.of(body("status" to "paused", "rest_deadline_utc" to at)))
        assertNull(FollowerRestDeadline.of(body("status" to "ended", "rest_deadline_utc" to at)))
    }

    @Test
    fun anUnreadableDeadlineGivesNone() {
        assertNull(FollowerRestDeadline.of(body("status" to "active", "rest_deadline_utc" to "soon")))
    }

    @Test
    fun otherMessageBodiesGiveNone() {
        assertNull(FollowerRestDeadline.of(WatchMessageBody.PlansSnapshot(JsonObject(emptyMap()))))
    }
}
