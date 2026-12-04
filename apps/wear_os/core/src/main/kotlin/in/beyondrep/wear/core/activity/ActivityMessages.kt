package `in`.beyondrep.wear.core.activity

import `in`.beyondrep.wear.core.contracts.WatchMessage
import `in`.beyondrep.wear.core.contracts.WatchMessageBody
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.time.Instant
import kotlin.math.roundToInt

/** Builds strictly validated watch-owned activity payloads without raw routes or vitals. */
object ActivityMessages {
    private fun timestamp(millis: Long) = JsonPrimitive(Instant.ofEpochMilli(millis).toString())

    fun live(
        session: ActivitySession,
        id: String,
        name: String,
        accountKey: String,
        messageId: String,
        sentAtMillis: Long,
        sequence: Int,
        applied: List<String> = emptyList(),
        rejected: Map<String, String> = emptyMap(),
    ): WatchMessage {
        require(sentAtMillis >= session.lastUpdatedAtMillis)
        val status = when (session.phase) {
            ActivityPhase.ACTIVE -> "active"
            ActivityPhase.PAUSED -> "paused"
            ActivityPhase.COMPLETED, ActivityPhase.DISCARDED -> "ended"
        }
        val activity = linkedMapOf<String, JsonElement>(
            "kind" to JsonPrimitive(session.kind.wireValue),
            "indoor" to JsonPrimitive(session.indoor),
        )
        session.distanceMeters?.let { activity["distance_meters"] = JsonPrimitive(it) }
        session.movingSeconds?.let { activity["moving_seconds"] = JsonPrimitive(it) }
        val distance = session.distanceMeters
        val moving = session.movingSeconds
        if (distance != null && distance > 0 && moving != null && moving > 0) {
            if (session.kind == ActivityKind.CYCLE) {
                val speed = distance.toDouble() / moving
                if (speed <= 100) activity["speed_meters_per_second"] = JsonPrimitive(speed)
            } else {
                val pace = (moving.toDouble() * 1000 / distance)
                if (pace in 1.0..9_999_999.0) {
                    activity["pace_seconds_per_km"] = JsonPrimitive(pace.roundToInt())
                }
            }
        }
        val body = linkedMapOf<String, JsonElement>(
            "session_id" to JsonPrimitive(id), "owner" to JsonPrimitive("watch"),
            "status" to JsonPrimitive(status), "name" to JsonPrimitive(name),
            "started_at_utc" to timestamp(session.startedAtMillis),
            "last_sequence" to JsonPrimitive(sequence), "exercises" to JsonArray(emptyList()),
            "activity" to JsonObject(activity),
        )
        if (status == "ended") {
            body["end_reason"] = JsonPrimitive(
                if (session.phase == ActivityPhase.COMPLETED) "completed" else "discarded",
            )
        }
        session.pausedAtMillis?.let { body["paused_at_utc"] = timestamp(it) }
        if (session.pausedMillis > 0) body["paused_seconds"] = JsonPrimitive(session.pausedMillis / 1000)
        if (applied.isNotEmpty()) body["applied_command_ids"] = JsonArray(applied.distinct().takeLast(20).map { JsonPrimitive(it) })
        if (rejected.isNotEmpty()) body["rejected_commands"] = JsonArray(rejected.entries.toList().takeLast(20).map {
            JsonObject(mapOf("command_id" to JsonPrimitive(it.key), "reason" to JsonPrimitive(it.value)))
        })
        val message = WatchMessage(
            messageId, Instant.ofEpochMilli(sentAtMillis).toString(), accountKey,
            WatchMessageBody.SessionState(id, JsonObject(body)),
        )
        return WatchMessage.decode(message.encode())
    }

    /** The caller must atomically journal this completion before exposing Saved or sending it. */
    fun completed(
        session: ActivitySession,
        id: String,
        name: String,
        accountKey: String,
        messageId: String,
        sentAtMillis: Long,
        sequence: Int,
        offsetMinutes: Int,
    ): WatchMessage {
        require(session.phase == ActivityPhase.COMPLETED)
        val endedAt = checkNotNull(session.endedAtMillis)
        require(sentAtMillis >= endedAt)
        val distance = session.distanceMeters?.takeIf { it > 0 }
        val activity = JsonObject(
            mapOf(
                "kind" to JsonPrimitive(session.kind.wireValue),
                "indoor" to JsonPrimitive(session.indoor),
                "distance_meters" to (distance?.let { JsonPrimitive(it) } ?: JsonNull),
                "distance_source" to (distance?.let { JsonPrimitive("platform_measured") } ?: JsonNull),
                "moving_seconds" to (session.movingSeconds?.let { JsonPrimitive(it) } ?: JsonNull),
                "effort" to JsonNull,
            ),
        )
        val workout = JsonObject(
            mapOf(
                "schema_version" to JsonPrimitive(1), "workout_id" to JsonPrimitive(id),
                "origin" to JsonPrimitive("beyondrep_watch"), "status" to JsonPrimitive("completed"),
                "name" to JsonPrimitive(name), "started_at_utc" to timestamp(session.startedAtMillis),
                "completed_at_utc" to timestamp(endedAt), "original_offset_minutes" to JsonPrimitive(offsetMinutes),
                "exercises" to JsonArray(emptyList()), "activity" to activity,
            ),
        )
        val body = JsonObject(mapOf("workout" to workout, "last_sequence" to JsonPrimitive(sequence)))
        return WatchMessage.decode(
            WatchMessage(
                messageId, Instant.ofEpochMilli(sentAtMillis).toString(), accountKey,
                WatchMessageBody.CompletedWorkout(id, sequence, null, body),
            ).encode(),
        )
    }
}
