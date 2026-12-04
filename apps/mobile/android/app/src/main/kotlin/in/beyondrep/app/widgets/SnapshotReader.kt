package `in`.beyondrep.app.widgets

import org.json.JSONArray
import org.json.JSONObject
import org.json.JSONTokener
import java.io.File
import java.math.BigInteger
import java.time.Instant
import java.time.LocalDate

/**
 * Strict reader for contracts/widget_snapshot/v1. Read-only: it never writes, copies or logs the
 * snapshot (ADR-0024). Any violation (unknown key, wrong type, null, out-of-range value, bad
 * cross-field rule, size over the cap) or I/O error gives null, which callers show as "no data".
 */
object SnapshotReader {
    private const val MAX_BYTES = 8192

    private val utcPattern = Regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\\.[0-9]{3}Z$")
    private val datePattern = Regex("^[0-9]{4}-[0-9]{2}-[0-9]{2}$")
    private val accountKeyPattern = Regex("^[0-9a-f]{64}$")
    private val uuidPattern =
        Regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$")

    private class Invalid(message: String) : Exception(message)

    fun parse(json: String): Snapshot? {
        return try {
            if (json.toByteArray(Charsets.UTF_8).size > MAX_BYTES) return null
            val tokener = JSONTokener(json)
            val root = JSONObject(tokener)
            if (tokener.nextClean() != '\u0000') return null
            snapshot(root)
        } catch (_: Exception) {
            null
        } catch (_: StackOverflowError) {
            // Deeply nested input must be "no snapshot", never a crash.
            null
        }
    }

    fun read(file: File): Snapshot? =
        try {
            if (!file.isFile || file.length() > MAX_BYTES) null else parse(file.readText(Charsets.UTF_8))
        } catch (_: Exception) {
            null
        } catch (_: StackOverflowError) {
            null
        }

    // ---- helpers -------------------------------------------------------------------------

    private fun fail(message: String): Nothing = throw Invalid(message)

    private fun JSONObject.checkKeys(allowed: Set<String>, required: Set<String>) {
        val present = keys().asSequence().toSet()
        if (!allowed.containsAll(present)) fail("unknown key")
        if (!present.containsAll(required)) fail("missing key")
    }

    private fun JSONObject.obj(key: String): JSONObject = get(key) as? JSONObject ?: fail("$key not an object")

    private fun JSONObject.str(key: String, min: Int = 0, max: Int = Int.MAX_VALUE): String {
        val v = get(key) as? String ?: fail("$key not a string")
        val n = v.codePointCount(0, v.length)
        if (n < min || n > max) fail("$key length")
        return v
    }

    private fun JSONObject.bool(key: String): Boolean = get(key) as? Boolean ?: fail("$key not a boolean")

    private fun JSONObject.long(key: String, min: Long, max: Long): Long {
        val n =
            when (val v = get(key)) {
                is Int -> v.toLong()
                is Long -> v
                is BigInteger -> if (v.bitLength() < 63) v.toLong() else fail("$key range")
                else -> fail("$key not an integer")
            }
        if (n < min || n > max) fail("$key range")
        return n
    }

    private fun JSONObject.int(key: String, min: Int, max: Int): Int = long(key, min.toLong(), max.toLong()).toInt()

    private fun JSONObject.utc(key: String): Instant {
        val v = str(key)
        if (!utcPattern.matches(v)) fail("$key format")
        return Instant.parse(v)
    }

    private fun JSONObject.date(key: String): LocalDate {
        val v = str(key)
        if (!datePattern.matches(v)) fail("$key format")
        return LocalDate.parse(v)
    }

    private fun JSONObject.uuid(key: String): String {
        val v = str(key)
        if (!uuidPattern.matches(v)) fail("$key format")
        return v
    }

    private fun JSONObject.array(key: String, minItems: Int, maxItems: Int): JSONArray {
        val a = get(key) as? JSONArray ?: fail("$key not an array")
        if (a.length() < minItems || a.length() > maxItems) fail("$key size")
        return a
    }

    private fun JSONObject.optInt(key: String, min: Int, max: Int): Int? = if (has(key)) int(key, min, max) else null

    private fun JSONArray.objects(): List<JSONObject> = List(length()) { get(it) as? JSONObject ?: fail("item not an object") }

    // ---- sections ------------------------------------------------------------------------

    private fun snapshot(o: JSONObject): Snapshot {
        o.checkKeys(
            setOf("schema_version", "account_key", "generated_at_utc", "local_date", "expires_at_utc", "units", "locale_hints", "training", "health"),
            setOf("schema_version", "account_key", "generated_at_utc", "local_date", "expires_at_utc", "units", "locale_hints", "training"),
        )
        if (o.long("schema_version", 1, 1) != 1L) fail("schema_version")
        val accountKey = o.str("account_key")
        if (!accountKeyPattern.matches(accountKey)) fail("account_key")
        val generatedAt = o.utc("generated_at_utc")
        val expiresAt = o.utc("expires_at_utc")
        if (!expiresAt.isAfter(generatedAt)) fail("expires_at_utc")
        val units = o.obj("units").also { it.checkKeys(setOf("load"), setOf("load")) }
        val load =
            when (units.str("load")) {
                "kg" -> LoadUnit.KG
                "lb" -> LoadUnit.LB
                else -> fail("load")
            }
        val hints = o.obj("locale_hints").also { it.checkKeys(setOf("uses_24h"), setOf("uses_24h")) }
        return Snapshot(
            accountKey = accountKey,
            generatedAt = generatedAt,
            localDate = o.date("local_date"),
            expiresAt = expiresAt,
            load = load,
            uses24h = hints.bool("uses_24h"),
            training = training(o.obj("training")),
            health = if (o.has("health")) health(o.obj("health")) else null,
        )
    }

    private fun training(o: JSONObject): Training {
        o.checkKeys(
            setOf("active_session", "next_workout", "week", "recovery", "latest_workout"),
            setOf("week"),
        )
        return Training(
            activeSession = if (o.has("active_session")) activeSession(o.obj("active_session")) else null,
            nextWorkout = if (o.has("next_workout")) nextWorkout(o.obj("next_workout")) else null,
            week = week(o.obj("week")),
            recovery = if (o.has("recovery")) o.array("recovery", 1, 8).objects().map(::recoveryGroup) else emptyList(),
            latestWorkout = if (o.has("latest_workout")) latestWorkout(o.obj("latest_workout")) else null,
        )
    }

    private fun activeSession(o: JSONObject): ActiveSession {
        o.checkKeys(
            setOf("source", "kind", "title", "started_at_utc", "paused"),
            setOf("source", "kind", "title", "started_at_utc"),
        )
        val source = o.str("source")
        if (source != "phone" && source != "watch") fail("source")
        val kind = o.str("kind")
        if (kind != "strength" && kind != "activity") fail("kind")
        return ActiveSession(
            source = source,
            kind = kind,
            title = o.str("title", 1, 60),
            startedAt = o.utc("started_at_utc"),
            paused = if (o.has("paused")) o.bool("paused") else false,
        )
    }

    private fun nextWorkout(o: JSONObject): NextWorkout {
        o.checkKeys(
            setOf("program_uuid", "plan_uuid", "program_title", "workout_title", "position", "round_length", "exercise_count", "set_count", "muscle_groups"),
            setOf("program_uuid", "plan_uuid", "program_title", "workout_title", "position", "round_length", "exercise_count", "set_count"),
        )
        val groups =
            if (o.has("muscle_groups")) {
                val a = o.array("muscle_groups", 1, 4)
                List(a.length()) {
                    val v = a.get(it) as? String ?: fail("muscle group")
                    if (v.codePointCount(0, v.length) !in 1..24) fail("muscle group length")
                    v
                }
            } else {
                emptyList()
            }
        return NextWorkout(
            programUuid = o.uuid("program_uuid"),
            planUuid = o.uuid("plan_uuid"),
            programTitle = o.str("program_title", 1, 60),
            workoutTitle = o.str("workout_title", 1, 60),
            position = o.int("position", 1, 30),
            roundLength = o.int("round_length", 1, 30),
            exerciseCount = o.int("exercise_count", 0, 60),
            setCount = o.int("set_count", 0, 600),
            muscleGroups = groups,
        )
    }

    private fun week(o: JSONObject): Week {
        o.checkKeys(
            setOf("week_start_local_date", "workouts_done", "target", "day_counts", "training_minutes", "volume", "streak_weeks"),
            setOf("week_start_local_date", "workouts_done", "day_counts", "training_minutes", "streak_weeks"),
        )
        val days = o.array("day_counts", 7, 7)
        val counts =
            List(days.length()) {
                val n =
                    when (val v = days.get(it)) {
                        is Int -> v
                        else -> fail("day count type")
                    }
                if (n !in 0..20) fail("day count range")
                n
            }
        return Week(
            weekStart = o.date("week_start_local_date"),
            workoutsDone = o.int("workouts_done", 0, 99),
            target = o.optInt("target", 1, 30),
            dayCounts = counts,
            trainingMinutes = o.int("training_minutes", 0, 10080),
            volume = if (o.has("volume")) o.long("volume", 1, Long.MAX_VALUE) else null,
            streakWeeks = o.int("streak_weeks", 0, 520),
        )
    }

    private fun recoveryGroup(o: JSONObject): RecoveryGroup {
        o.checkKeys(setOf("group", "load_milli", "recovered"), setOf("group", "load_milli", "recovered"))
        return RecoveryGroup(o.str("group", 1, 24), o.int("load_milli", 0, 1000), o.bool("recovered"))
    }

    private fun latestWorkout(o: JSONObject): LatestWorkout {
        val keys = setOf("title", "finished_local_date", "duration_minutes", "set_count")
        o.checkKeys(keys, keys)
        return LatestWorkout(
            title = o.str("title", 1, 60),
            finishedLocalDate = o.date("finished_local_date"),
            durationMinutes = o.int("duration_minutes", 0, 1440),
            setCount = o.int("set_count", 0, 600),
        )
    }

    private fun health(o: JSONObject): Health {
        o.checkKeys(
            setOf("connection", "stale", "energy", "sleep", "heart", "activity", "body"),
            setOf("connection"),
        )
        if (o.str("connection") != "connected") fail("connection")
        if (o.has("stale") && !o.bool("stale")) fail("stale must be true when present")
        return Health(
            stale = o.has("stale"),
            energy = if (o.has("energy")) energy(o.obj("energy")) else null,
            sleep = if (o.has("sleep")) sleep(o.obj("sleep")) else null,
            heart = if (o.has("heart")) heart(o.obj("heart")) else null,
            activity = if (o.has("activity")) activity(o.obj("activity")) else null,
            body = if (o.has("body")) body(o.obj("body")) else null,
        )
    }

    private fun energy(o: JSONObject): Energy {
        if (o.has("learning_days_left")) {
            o.checkKeys(setOf("learning_days_left"), setOf("learning_days_left"))
            return Energy.Learning(o.int("learning_days_left", 1, 30))
        }
        val keys = setOf("score", "band", "headline", "as_of_utc")
        o.checkKeys(keys, keys)
        val band =
            when (o.str("band")) {
                "good" -> Band.GOOD
                "fair" -> Band.FAIR
                "low" -> Band.LOW
                else -> fail("band")
            }
        return Energy.Scored(o.int("score", 0, 100), band, o.str("headline", 1, 24), o.utc("as_of_utc"))
    }

    private fun sleep(o: JSONObject): Sleep {
        o.checkKeys(
            setOf("asleep_minutes", "score", "deep_minutes", "rem_minutes", "core_minutes"),
            setOf("asleep_minutes"),
        )
        return Sleep(
            asleepMinutes = o.int("asleep_minutes", 0, 1440),
            score = o.optInt("score", 0, 100),
            deepMinutes = o.optInt("deep_minutes", 0, 1440),
            remMinutes = o.optInt("rem_minutes", 0, 1440),
            coreMinutes = o.optInt("core_minutes", 0, 1440),
        )
    }

    private fun heart(o: JSONObject): Heart {
        o.checkKeys(setOf("resting_bpm", "hrv_ms"), emptySet())
        if (o.length() == 0) fail("heart empty")
        return Heart(o.optInt("resting_bpm", 25, 250), o.optInt("hrv_ms", 1, 500))
    }

    private fun activity(o: JSONObject): Activity {
        o.checkKeys(setOf("steps", "active_kcal"), emptySet())
        if (o.length() == 0) fail("activity empty")
        return Activity(o.optInt("steps", 0, 200000), o.optInt("active_kcal", 0, 20000))
    }

    private fun body(o: JSONObject): Body {
        o.checkKeys(setOf("weight_kg", "measured_local_date"), setOf("weight_kg", "measured_local_date"))
        val w =
            when (val v = o.get("weight_kg")) {
                is Number -> v.toDouble()
                else -> fail("weight_kg type")
            }
        if (w < 20.0 || w > 400.0) fail("weight_kg range")
        return Body(w, o.date("measured_local_date"))
    }
}
