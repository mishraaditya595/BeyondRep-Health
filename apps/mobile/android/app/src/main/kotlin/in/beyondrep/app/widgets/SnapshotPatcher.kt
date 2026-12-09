package `in`.beyondrep.app.widgets

import org.json.JSONObject
import java.time.Instant
import java.time.ZoneId

/**
 * Updates only today's steps and active energy inside an existing widget snapshot (ADR-0024
 * amendment), so a background worker can refresh them without the Dart code that built the file.
 * Everything else stays as the app wrote it, including `generated_at_utc`. Returns null, and
 * nothing is written, when the text is not a v1 snapshot for today with connected health, has
 * expired, would not change, or would pass the 8192 byte cap. A null reading leaves that key as
 * it was; a value is never written as 0 unless Health Connect reported 0. A file generated at or
 * after [readAt] (when the sums were read) is left alone.
 */
object SnapshotPatcher {
    private const val MAX_BYTES = 8192

    fun patch(
        json: String,
        steps: Long?,
        activeKcal: Long?,
        now: Instant,
        zone: ZoneId,
        readAt: Instant = now,
    ): String? {
        if (steps == null && activeKcal == null) return null
        return try {
            val root = JSONObject(json)
            if (root.optInt("schema_version", -1) != 1) return null
            val health = root.optJSONObject("health") ?: return null
            if (health.optString("connection") != "connected") return null
            if (root.optString("local_date") != now.atZone(zone).toLocalDate().toString()) return null
            val expires = Instant.parse(root.optString("expires_at_utc"))
            if (!now.isBefore(expires)) return null
            // The app wrote a newer file while the sums were being read: its values win.
            if (!Instant.parse(root.optString("generated_at_utc")).isBefore(readAt)) return null
            val activity = health.optJSONObject("activity") ?: JSONObject().also { health.put("activity", it) }
            var changed = false
            if (steps != null) changed = put(activity, "steps", steps.coerceIn(0, 200_000)) || changed
            if (activeKcal != null) changed = put(activity, "active_kcal", activeKcal.coerceIn(0, 20_000)) || changed
            if (!changed) return null
            val out = root.toString()
            if (out.toByteArray(Charsets.UTF_8).size > MAX_BYTES) null else out
        } catch (_: Exception) {
            null
        }
    }

    private fun put(activity: JSONObject, key: String, value: Long): Boolean {
        if (activity.has(key) && activity.optLong(key, -1) == value) return false
        activity.put(key, value)
        return true
    }
}
