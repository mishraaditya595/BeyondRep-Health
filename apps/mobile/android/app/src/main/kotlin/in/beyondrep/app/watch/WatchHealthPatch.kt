package `in`.beyondrep.app.watch

import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject
import java.time.Instant
import java.time.LocalDate
import java.time.ZoneId
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

/**
 * What a background Health Connect read found. `null` means not read (or the read failed);
 * an empty list or map means read and nothing there. A missing value is left out of the
 * message, never sent as 0.
 */
data class WatchHealthReadings(
    val stepsToday: Long?,
    val activeKcalToday: Long?,
    val nights: List<SleepNight>?,
    val dailySteps: Map<LocalDate, Long>?,
)

/** A new `health_snapshot` message to put on the Data Layer, and whether to send it urgently. */
data class PatchedHealth(val json: String, val urgent: Boolean)

/**
 * Refreshes the `health_snapshot` message the phone app last wrote, from a background read,
 * so the watch's sleep and steps screens fill without opening the phone app (ADR-0024,
 * amendment 2026-12-14). Pure: no Android, no clock.
 *
 * - Same day: steps and active energy are replaced; last night's sleep and missing week values
 *   are added only where the phone app sent none. Readiness, scores, heart and HRV stay as the
 *   phone app wrote them.
 * - New day: the old day's values are stale, so the message is rebuilt from the background read
 *   alone (steps, active energy, last night's sleep, the week). Readiness, scores, heart and HRV
 *   wait for the phone app.
 * - A message for a later day, for another type or schema, or without an account is left alone.
 */
object WatchHealthPatch {
    /** Which reads a run needs: [newDay] or [missingSleep] means sleep and the week. */
    data class ReadPlan(val newDay: Boolean, val missingSleep: Boolean)

    private val utc: DateTimeFormatter = DateTimeFormatter.ofPattern("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'")
        .withZone(ZoneOffset.UTC)

    /** Whole milliseconds, like the phone app, because the watch reads three fractional digits. */
    fun utcString(t: Instant): String = utc.format(t)

    fun readPlan(current: String, now: Instant, zone: ZoneId): ReadPlan? {
        val parsed = parse(current) ?: return null
        val today = now.atZone(zone).toLocalDate()
        if (parsed.date.isAfter(today)) return null
        val newDay = parsed.date.isBefore(today)
        return ReadPlan(newDay = newDay, missingSleep = newDay || !parsed.body.has("sleep"))
    }

    fun patch(
        current: String,
        readings: WatchHealthReadings,
        readAt: Instant,
        now: Instant,
        zone: ZoneId,
        messageId: String,
    ): PatchedHealth? {
        val parsed = parse(current) ?: return null
        // The day of the read, not of the write: totals read at 23:59 are never dated tomorrow.
        // (`atZone`, not `LocalDate.ofInstant`, which Android only has from API 34.)
        val today = readAt.atZone(zone).toLocalDate()
        val result = when {
            parsed.date.isAfter(today) -> null
            parsed.date == today -> sameDay(parsed.body, readings, today)
            else -> newDay(readings, today)
        } ?: return null
        val (body, urgent) = result
        body.put("as_of_utc", utcString(readAt))
        val message = JSONObject()
            .put("schema_version", 1)
            .put("message_id", messageId)
            .put("type", "health_snapshot")
            .put("sent_at_utc", utcString(now))
            .put("account_key", parsed.message.getString("account_key"))
        if (parsed.message.has("link_revision")) message.put("link_revision", parsed.message.get("link_revision"))
        message.put("body", body)
        return PatchedHealth(message.toString(), urgent)
    }

    private class Parsed(val message: JSONObject, val body: JSONObject, val date: LocalDate)

    private fun parse(json: String): Parsed? = try {
        val message = JSONObject(json)
        val key = message.optString("account_key")
        val body = message.optJSONObject("body")
        if (message.optInt("schema_version", -1) != 1 ||
            message.optString("type") != "health_snapshot" ||
            key.isEmpty() ||
            body == null
        ) {
            null
        } else {
            Parsed(message, body, LocalDate.parse(body.getString("local_date")))
        }
    } catch (_: JSONException) {
        null
    } catch (_: java.time.format.DateTimeParseException) {
        null
    }

    private fun sameDay(original: JSONObject, readings: WatchHealthReadings, today: LocalDate): Pair<JSONObject, Boolean>? {
        val body = JSONObject(original.toString())
        val week = weekMap(body)
        var changed = false
        var urgent = false

        fun set(target: JSONObject, key: String, value: Long) {
            if (!target.has(key) || target.optLong(key, -1) != value) {
                target.put(key, value)
                changed = true
            }
        }

        fun fill(target: JSONObject, key: String, value: Long) {
            if (!target.has(key)) {
                target.put(key, value)
                changed = true
            }
        }

        readings.stepsToday?.let {
            set(body, "steps", it)
            set(week.getOrPut(today) { JSONObject() }, "steps", it)
        }
        readings.activeKcalToday?.let { set(body, "active_energy_kcal", it) }

        val nights = readings.nights.orEmpty().associateBy { it.date }
        val lastNight = nights[today]
        if (lastNight != null && !body.has("sleep")) {
            body.put("sleep", sleepJson(lastNight))
            fill(week.getOrPut(today) { JSONObject() }, "asleep_minutes", lastNight.asleepMinutes.toLong())
            changed = true
            urgent = true
        }
        for (back in 1L..6L) {
            val day = today.minusDays(back)
            val night = nights[day]
            val steps = readings.dailySteps?.get(day)
            if (night == null && steps == null) continue
            val entry = week.getOrPut(day) { JSONObject() }
            night?.let { fill(entry, "asleep_minutes", it.asleepMinutes.toLong()) }
            steps?.let { fill(entry, "steps", it) }
        }
        if (!changed) return null
        putWeek(body, week, today)
        return body to urgent
    }

    private fun newDay(readings: WatchHealthReadings, today: LocalDate): Pair<JSONObject, Boolean>? {
        val body = JSONObject().put("local_date", today.toString())
        readings.stepsToday?.let { body.put("steps", it) }
        readings.activeKcalToday?.let { body.put("active_energy_kcal", it) }
        val nights = readings.nights.orEmpty().associateBy { it.date }
        nights[today]?.let { body.put("sleep", sleepJson(it)) }
        val week = sortedMapOf<LocalDate, JSONObject>()
        for (back in 6L downTo 0L) {
            val day = today.minusDays(back)
            val entry = JSONObject()
            nights[day]?.let { entry.put("asleep_minutes", it.asleepMinutes) }
            val steps = if (back == 0L) readings.stepsToday else readings.dailySteps?.get(day)
            steps?.let { entry.put("steps", it) }
            if (entry.length() > 0) week[day] = entry
        }
        if (body.length() == 1 && week.isEmpty()) return null
        putWeek(body, week, today)
        return body to true
    }

    private fun sleepJson(night: SleepNight): JSONObject {
        val sleep = JSONObject().put("asleep_minutes", night.asleepMinutes)
        if (night.hasStages) {
            sleep.put("deep_minutes", night.deepMinutes)
                .put("core_minutes", night.lightMinutes)
                .put("rem_minutes", night.remMinutes)
                .put("awake_minutes", night.awakeMinutes)
        }
        return sleep
    }

    private fun weekMap(body: JSONObject): MutableMap<LocalDate, JSONObject> {
        val out = sortedMapOf<LocalDate, JSONObject>()
        val week = body.optJSONArray("week") ?: return out
        for (i in 0 until week.length()) {
            val entry = week.optJSONObject(i) ?: continue
            val date = runCatching { LocalDate.parse(entry.getString("local_date")) }.getOrNull() ?: continue
            out[date] = entry
        }
        return out
    }

    /** Ascending, the 7 days ending today, days with nothing left out; no week when empty. */
    private fun putWeek(body: JSONObject, week: Map<LocalDate, JSONObject>, today: LocalDate) {
        val first = today.minusDays(6)
        val array = JSONArray()
        for ((day, entry) in week.toSortedMap()) {
            if (day.isBefore(first) || day.isAfter(today)) continue
            val values = JSONObject().put("local_date", day.toString())
            for (key in entry.keys()) if (key != "local_date") values.put(key, entry.get(key))
            if (values.length() > 1) array.put(values)
        }
        if (array.length() == 0) body.remove("week") else body.put("week", array)
    }
}
