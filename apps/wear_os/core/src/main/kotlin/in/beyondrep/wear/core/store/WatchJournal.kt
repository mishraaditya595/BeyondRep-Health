package `in`.beyondrep.wear.core.store

import `in`.beyondrep.wear.core.link.PhoneStateOrder
import `in`.beyondrep.wear.core.activity.ActivityRoutePacket
import `in`.beyondrep.wear.core.activity.RoutePoint
import `in`.beyondrep.wear.core.activity.ActivityKind
import `in`.beyondrep.wear.core.activity.ActivityMessages
import `in`.beyondrep.wear.core.activity.ActivityPhase
import `in`.beyondrep.wear.core.activity.ActivitySession
import `in`.beyondrep.wear.core.contracts.ContractException
import `in`.beyondrep.wear.core.contracts.WatchMessage
import `in`.beyondrep.wear.core.contracts.WatchMessageBody
import `in`.beyondrep.wear.core.contracts.WatchTimestamp
import `in`.beyondrep.wear.core.contracts.WorkoutEventV2
import `in`.beyondrep.wear.core.glance.HealthJson
import `in`.beyondrep.wear.core.session.ReplayedSet
import `in`.beyondrep.wear.core.session.ReplayedWorkout
import `in`.beyondrep.wear.core.session.WorkoutReplay
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.time.Instant

/** What an applied `ack` did to a session. (Swift also has `linked`; Wear sends no `workout_link`.) */
sealed interface AckEffect {
    data class Delivered(val sessionId: String) : AckEffect
    data class Rejected(val sessionId: String) : AckEffect
}

/**
 * The workout the watch follows on the phone, so a relaunch mid-workout recovers it. `phase` is
 * `following`, or `finishing` once the phone said it finished.
 */
data class FollowerRow(val sessionId: String, val accountKey: String, val joinedAtMs: Long, val phase: String)

data class BindingState(val accountKey: String, val messageId: String, val sentAtMs: Long)
data class Binding(val accountKey: String, val unit: String)
data class CommandResult(val result: String, val reason: String?)
data class CommandLogEntry(val commandId: String, val result: String, val reason: String?)
data class WaitingCounts(val thisAccount: Int, val otherAccounts: Int)
data class SessionAccount(val sessionId: String, val accountKey: String)
data class ActiveSession(
    val sessionId: String,
    val events: List<WorkoutEventV2>,
    val state: ReplayedWorkout,
    val commandIds: Set<String>,
)

data class ActivityRow(
    val id: String, val accountKey: String, val offsetMinutes: Int,
    val sequence: Int, val session: ActivitySession,
) {
    val name: String get() = (if (session.indoor) "Indoor " else "Outdoor ") + session.kind.wireValue
}

class JournalException(message: String) : Exception(message)

/**
 * Today's latest passive values the watch read itself (Health Services `STEPS_DAILY` and
 * `HEART_RATE_BPM`) for one account. Shown only on complications and Tiles; never sent, queued
 * or logged. Missing is null, never 0.
 */
data class PassiveToday(
    val accountKey: String,
    val localDate: String,
    val steps: Int?,
    val bpm: Int?,
    val bpmAtMs: Long?,
    val stepsBaseline: StepsBaseline? = null,
)

/**
 * The watch's own step total for today when the phone's `health_snapshot` with [phoneAsOfUtc]
 * arrived. The complications add the watch's steps since then to the phone's count, so steps keep
 * moving while the phone app is closed (contract README, "Complication cases").
 */
data class StepsBaseline(val phoneAsOfUtc: String, val steps: Int)

/** The running session a complication shows as Resume: its title and start. */
data class SessionLine(val title: String, val startedAt: Instant)

/**
 * The watch's durable store: event journal, outbound message queue (outbox), session state, and the
 * phone's plans and today's health snapshot (port of WatchJournal.swift). One transaction per user
 * action writes state and the outbound message together, so after a crash both exist or neither
 * does. The schema is Swift's journal version 8 without the `links` table (Wear sends no
 * `workout_link`), plus `session_health` (stage 3b: the heart rate and calories of a finished
 * workout, kept only until the phone's ack or 7 days); `user_version` 4 includes activity checkpoints, live follower snapshots and local route points. Every table is created
 * with IF NOT EXISTS, so a stage 3a database (`user_version` 1) gains the new table and keeps its rows.
 * `user_version` 5 adds `passive_today`: one row with today's passive steps and latest heart rate
 * (with its time) for the bound account, for complications and Tiles only. It has no calories
 * column, because Health Services `CALORIES_DAILY` is total (not active) calories. The row is
 * replaced on each update, never summed, is not returned for another local date (and deleted then),
 * and goes with the account on sign-out, an account change and a dropped binding (`clearAccount`).
 * It never enters the outbox or any message.
 * `user_version` 6 adds `passive_baseline`: the watch's passive steps when a phone
 * `health_snapshot` for the same account and date was stored, or the first passive steps after it
 * when it came first, keyed by that snapshot's `as_of_utc` ([StepsBaseline]). It lives and goes exactly like `passive_today`.
 */
class WatchJournal(
    private val db: SqlDatabase,
    private val clock: () -> Instant = Instant::now,
    private val makeId: () -> String = { java.util.UUID.randomUUID().toString().lowercase() },
) {
    init {
        db.transaction {
            db.execute("CREATE TABLE IF NOT EXISTS events(event_id TEXT PRIMARY KEY, session_id TEXT NOT NULL, sequence INTEGER NOT NULL, json TEXT NOT NULL)")
            db.execute("CREATE TABLE IF NOT EXISTS outbox(message_id TEXT PRIMARY KEY, account_key TEXT NOT NULL, json TEXT NOT NULL, created_at TEXT NOT NULL, type TEXT NOT NULL DEFAULT '', session_id TEXT NOT NULL DEFAULT '')")
            db.execute("CREATE TABLE IF NOT EXISTS sessions(session_id TEXT PRIMARY KEY, account_key TEXT NOT NULL, status TEXT NOT NULL, state_json TEXT NOT NULL, delivery TEXT, template_json TEXT)")
            db.execute("CREATE TABLE IF NOT EXISTS plans(account_key TEXT PRIMARY KEY, json TEXT NOT NULL)")
            db.execute("CREATE TABLE IF NOT EXISTS applied_commands(session_id TEXT NOT NULL, command_id TEXT NOT NULL, result TEXT NOT NULL DEFAULT 'applied', reason TEXT, applied_at_ms INTEGER NOT NULL DEFAULT 0, PRIMARY KEY(session_id, command_id))")
            db.execute("CREATE TABLE IF NOT EXISTS health(account_key TEXT PRIMARY KEY, local_date TEXT NOT NULL, json TEXT NOT NULL)")
            db.execute("CREATE TABLE IF NOT EXISTS binding(slot INTEGER PRIMARY KEY CHECK(slot = 1), account_key TEXT NOT NULL, unit TEXT NOT NULL, message_id TEXT NOT NULL DEFAULT '', sent_at_ms INTEGER NOT NULL DEFAULT 0)")
            db.execute("CREATE TABLE IF NOT EXISTS cleared(account_key TEXT PRIMARY KEY, sent_at_ms INTEGER NOT NULL)")
            db.execute("CREATE TABLE IF NOT EXISTS link_state(slot INTEGER PRIMARY KEY CHECK(slot = 1), last_received_ms INTEGER NOT NULL)")
            db.execute("CREATE TABLE IF NOT EXISTS follower(slot INTEGER PRIMARY KEY CHECK(slot = 1), session_id TEXT NOT NULL, account_key TEXT NOT NULL, joined_at_ms INTEGER NOT NULL, phase TEXT NOT NULL)")
            db.execute("CREATE TABLE IF NOT EXISTS session_health(session_id TEXT PRIMARY KEY, account_key TEXT NOT NULL, message_id TEXT NOT NULL, message_json TEXT NOT NULL, ended_at_ms INTEGER NOT NULL)")
            db.execute("CREATE TABLE IF NOT EXISTS activities(id TEXT PRIMARY KEY, account_key TEXT NOT NULL, offset_minutes INTEGER NOT NULL, sequence INTEGER NOT NULL, kind TEXT NOT NULL, indoor INTEGER NOT NULL, started_ms INTEGER NOT NULL, phase TEXT NOT NULL, updated_ms INTEGER NOT NULL, paused_ms INTEGER NOT NULL, paused_at_ms INTEGER, ended_ms INTEGER, distance_m INTEGER, moving_s INTEGER, delivery TEXT)")
            db.execute("CREATE INDEX IF NOT EXISTS activities_account_phase ON activities(account_key, phase)")
            db.execute("CREATE TABLE IF NOT EXISTS phone_live(slot INTEGER PRIMARY KEY CHECK(slot=1), account_key TEXT NOT NULL, json TEXT NOT NULL, received_ms INTEGER NOT NULL)")
            db.execute("CREATE TABLE IF NOT EXISTS activity_route_points(account_key TEXT NOT NULL, activity_id TEXT NOT NULL, ordinal INTEGER NOT NULL, segment INTEGER NOT NULL, lat INTEGER NOT NULL, lon INTEGER NOT NULL, elapsed INTEGER NOT NULL, accuracy INTEGER NOT NULL, PRIMARY KEY(activity_id, ordinal))")
            db.execute("CREATE TABLE IF NOT EXISTS activity_route_breaks(activity_id TEXT PRIMARY KEY, min_ms INTEGER NOT NULL)")
            db.execute("CREATE TABLE IF NOT EXISTS passive_today(slot INTEGER PRIMARY KEY CHECK(slot = 1), account_key TEXT NOT NULL, local_date TEXT NOT NULL, steps INTEGER, bpm INTEGER, bpm_at_ms INTEGER)")
            db.execute("CREATE TABLE IF NOT EXISTS passive_baseline(slot INTEGER PRIMARY KEY CHECK(slot = 1), account_key TEXT NOT NULL, local_date TEXT NOT NULL, phone_as_of_utc TEXT NOT NULL, steps INTEGER NOT NULL)")
            db.execute("PRAGMA user_version = 6")
        }
    }

    private fun text(v: String) = SqlValue.Text(v)
    private fun int(v: Long) = SqlValue.Int64(v)
    private fun int(v: Int) = SqlValue.Int64(v.toLong())

    private fun textAt(row: List<SqlValue>, index: Int): String? = (row.getOrNull(index) as? SqlValue.Text)?.v
    private fun intAt(row: List<SqlValue>, index: Int): Long? = (row.getOrNull(index) as? SqlValue.Int64)?.v

    private fun now(): String = WatchTimestamp.format(clock())

    private fun enqueue(message: WatchMessage, sessionId: String = "") {
        var owner = sessionId
        val body = message.body
        if (owner.isEmpty() && body is WatchMessageBody.WorkoutEvent) owner = body.event.header.sessionId
        db.execute(
            "INSERT OR IGNORE INTO outbox(message_id, account_key, json, created_at, type, session_id) VALUES(?,?,?,?,?,?)",
            listOf(text(message.messageId.lowercase()), text(message.accountKey), text(message.encode()), text(now()), text(message.type), text(owner)))
    }

    /** `ReplayedWorkout` as JSON, with the keys Swift's `Codable` writes (absent values omitted). */
    private fun stateJson(state: ReplayedWorkout): String {
        fun set(s: ReplayedSet): JsonElement {
            val out = linkedMapOf<String, JsonElement>(
                "setId" to JsonPrimitive(s.setId), "status" to JsonPrimitive(s.status), "kind" to JsonPrimitive(s.kind))
            s.reps?.let { out["reps"] = JsonPrimitive(it) }
            s.durationSeconds?.let { out["durationSeconds"] = JsonPrimitive(it) }
            s.loadGrams?.let { out["loadGrams"] = JsonPrimitive(it) }
            s.rpe?.let { out["rpe"] = JsonPrimitive(it) }
            out["history"] = JsonArray(s.history.map { JsonPrimitive(it) })
            return JsonObject(out)
        }
        return JsonObject(
            mapOf(
                "status" to JsonPrimitive(state.status), "sets" to JsonArray(state.sets.map(::set)),
                "volumeGrams" to JsonPrimitive(state.volumeGrams), "completedSets" to JsonPrimitive(state.completedSets),
                "gaps" to JsonArray(state.gaps.map { JsonPrimitive(it) }),
            ),
        ).toString()
    }

    /**
     * Stores the events (one session, in order), queues each for the phone and saves the session
     * state in one transaction: if anything throws, nothing is written. An event id already stored
     * is skipped; if every event is a repeat nothing changes. `commandId` (a phone command these
     * events answer) is stored in the same transaction so a late duplicate is ignored after a
     * restart. A `completed` message (the final workout) is queued in the same transaction.
     */
    fun record(
        events: List<WorkoutEventV2>,
        sessionState: ReplayedWorkout,
        completed: WatchMessage? = null,
        commandId: String? = null,
        template: String? = null,
    ) {
        val sessionId = events.firstOrNull()?.header?.sessionId ?: return
        db.transaction {
            var accountKey: String? = null
            for (event in events) if (event is WorkoutEventV2.WorkoutStarted) accountKey = event.payload.accountKey
            if (accountKey == null) {
                val rows = db.query("SELECT account_key FROM sessions WHERE session_id = ?", listOf(text(sessionId)))
                accountKey = rows.firstOrNull()?.let { textAt(it, 0) } ?: throw JournalException("unknown_session")
            }
            var inserted = 0
            for (event in events) {
                val header = event.header
                if (header.sessionId != sessionId) throw JournalException("unknown_session")
                val changed = db.execute(
                    "INSERT OR IGNORE INTO events(event_id, session_id, sequence, json) VALUES(?,?,?,?)",
                    listOf(text(header.eventId), text(header.sessionId), int(header.sequence), text(event.encode())))
                if (changed == 0) continue
                inserted += 1
                enqueue(WatchMessage(makeId(), now(), accountKey, WatchMessageBody.WorkoutEvent(event)))
            }
            if (inserted == 0) return@transaction
            if (completed != null) enqueue(completed, sessionId)
            db.execute(
                "INSERT INTO sessions(session_id, account_key, status, state_json) VALUES(?,?,?,?) " +
                    "ON CONFLICT(session_id) DO UPDATE SET status = excluded.status, state_json = excluded.state_json",
                listOf(text(sessionId), text(accountKey), text(sessionState.status), text(stateJson(sessionState))))
            if (template != null) {
                db.execute("UPDATE sessions SET template_json = ? WHERE session_id = ?", listOf(text(template), text(sessionId)))
            }
            // A discarded workout sends nothing: drop whatever was queued for it.
            if (sessionState.status == "abandoned") {
                db.execute("DELETE FROM outbox WHERE session_id = ?", listOf(text(sessionId)))
            }
            if (commandId != null) insertCommand(sessionId, commandId, "applied", null)
            // A discarded session leaves nothing to resend against; a completed one keeps its rows
            // until the phone's ack, so a resent `finish` stays a duplicate.
            if (sessionState.status == "abandoned") {
                db.execute("DELETE FROM applied_commands WHERE session_id = ? AND NOT EXISTS (SELECT 1 FROM activities WHERE id=?)", listOf(text(sessionId), text(sessionId)))
            }
        }
    }

    fun record(
        event: WorkoutEventV2,
        sessionState: ReplayedWorkout,
        completed: WatchMessage? = null,
        commandId: String? = null,
        template: String? = null,
    ) = record(listOf(event), sessionState, completed, commandId, template)

    private fun insertCommand(sessionId: String, commandId: String, result: String, reason: String?) {
        db.execute(
            "INSERT OR IGNORE INTO applied_commands(session_id, command_id, result, reason, applied_at_ms) VALUES(?,?,?,?,?)",
            listOf(
                text(sessionId), text(commandId.lowercase()), text(result),
                reason?.let { text(it) } ?: SqlValue.Null, int(clock().toEpochMilli())))
    }

    /** Remembers a phone command that changed no event: a rejected one, or one that had nothing to do. The first result for an id stands. */
    fun recordCommand(sessionId: String, commandId: String, result: String, reason: String?) =
        insertCommand(sessionId, commandId, result, reason)

    /** What the watch did with a phone command, null when it never saw the id. */
    fun commandResult(sessionId: String, commandId: String): CommandResult? {
        val rows = db.query(
            "SELECT result, reason FROM applied_commands WHERE session_id = ? AND command_id = ?",
            listOf(text(sessionId), text(commandId.lowercase())))
        val row = rows.firstOrNull() ?: return null
        val result = textAt(row, 0) ?: return null
        return CommandResult(result, textAt(row, 1))
    }

    /** Every command the session handled, oldest first. */
    fun commandLog(sessionId: String): List<CommandLogEntry> =
        db.query(
            "SELECT command_id, result, reason FROM applied_commands WHERE session_id = ? ORDER BY rowid",
            listOf(text(sessionId)),
        ).mapNotNull { row ->
            val id = textAt(row, 0) ?: return@mapNotNull null
            val result = textAt(row, 1) ?: return@mapNotNull null
            CommandLogEntry(id, result, textAt(row, 2))
        }

    private fun decodeAll(rows: List<List<SqlValue>>): List<WatchMessage> =
        rows.mapNotNull { row -> textAt(row, 0)?.let { WatchMessage.decode(it) } }

    fun pendingOutbox(limit: Int): List<WatchMessage> =
        decodeAll(db.query("SELECT json FROM outbox ORDER BY rowid LIMIT ?", listOf(int(limit))))

    /** Completed workouts waiting for the phone, oldest first. Event messages in the outbox are not returned. */
    fun pendingCompleted(limit: Int): List<WatchMessage> =
        decodeAll(db.query("SELECT json FROM outbox WHERE type = 'completed_workout' ORDER BY rowid LIMIT ?", listOf(int(limit))))

    /** Completed workouts of one account waiting for the phone, oldest first; the account is filtered in SQL, before [limit]. */
    fun pendingCompleted(accountKey: String, limit: Int): List<WatchMessage> =
        decodeAll(
            db.query(
                "SELECT json FROM outbox WHERE type = 'completed_workout' AND account_key = ? ORDER BY rowid LIMIT ?",
                listOf(text(accountKey), int(limit))))

    /**
     * Queues the finished workout and marks the session `queued` in one transaction. A second call
     * for the same message changes nothing, and a session already delivered or rejected stays that way.
     */
    fun queueCompleted(message: WatchMessage, sessionId: String) {
        db.transaction {
            enqueue(message, sessionId)
            db.execute("UPDATE sessions SET delivery = 'queued' WHERE session_id = ? AND delivery IS NULL", listOf(text(sessionId)))
        }
    }

    // Following a workout the phone owns

    /** Remembers the workout this watch follows (one at a time). */
    fun saveFollower(sessionId: String, accountKey: String, joinedAtMs: Long, phase: String) {
        db.execute(
            "INSERT OR REPLACE INTO follower(slot, session_id, account_key, joined_at_ms, phase) VALUES(1,?,?,?,?)",
            listOf(text(sessionId.lowercase()), text(accountKey), int(joinedAtMs), text(phase)))
    }

    fun follower(): FollowerRow? {
        val row = db.query("SELECT session_id, account_key, joined_at_ms, phase FROM follower WHERE slot = 1").firstOrNull() ?: return null
        return FollowerRow(textAt(row, 0) ?: return null, textAt(row, 1) ?: return null, intAt(row, 2) ?: return null, textAt(row, 3) ?: return null)
    }

    fun phoneState(key: String): WatchMessage? =
        db.query("SELECT json FROM phone_live WHERE slot=1 AND account_key=?", listOf(text(key)))
            .firstOrNull()?.let { textAt(it, 0) }?.let(WatchMessage::decode)

    fun phoneStateReceivedAt(key: String): Long? =
        db.query("SELECT received_ms FROM phone_live WHERE slot=1 AND account_key=?", listOf(text(key)))
            .firstOrNull()?.let { intAt(it, 0) }

    /** Never creates a second recording owner. The terminal snapshot stays as a replay tombstone. */
    fun savePhoneState(message: WatchMessage, receivedAtMs: Long): Boolean = db.transaction {
        val state = message.body as? WatchMessageBody.SessionState ?: return@transaction false
        val key = binding()?.accountKey ?: return@transaction false
        if (message.accountKey != key || activeActivity(key) != null || activeSession(key) != null) return@transaction false
        if (!PhoneStateOrder.accepts(phoneState(key), message)) return@transaction false
        db.execute("INSERT OR REPLACE INTO phone_live(slot,account_key,json,received_ms) VALUES(1,?,?,?)",
            listOf(text(key), text(message.encode()), int(receivedAtMs)))
        if (PhoneStateOrder.value(state, "status") == "ended") clearFollower()
        else saveFollower(state.sessionId, key, receivedAtMs, "following")
        true
    }

    fun clearFollower() {
        db.execute("DELETE FROM follower")
    }

    /**
     * Applies the phone's `ack` for a completed workout: the message, the session's other queued
     * messages, its events and applied commands are deleted and the session is marked `delivered`
     * (`stored`, `duplicate`) or `rejected`. An unknown or already applied id returns null.
     */
    fun applyAck(ackedMessageId: String, result: String): AckEffect? =
        db.transaction {
            val id = ackedMessageId.lowercase()
            val rows = db.query(
                "SELECT session_id FROM outbox WHERE message_id = ? AND type = 'completed_workout'", listOf(text(id)))
            val sessionId = rows.firstOrNull()?.let { textAt(it, 0) }
            if (sessionId == null) {
                // The phone's answer to a workout_health, whatever it says: the series is done.
                db.execute("DELETE FROM session_health WHERE message_id = ?", listOf(text(id)))
                return@transaction null
            }
            if (sessionId.isEmpty()) {
                db.execute("DELETE FROM outbox WHERE message_id = ?", listOf(text(id)))
                return@transaction null
            }
            val rejected = result == "rejected"
            // A rejected workout is never written to the phone, so its series would only wait for the
            // 7-day prune (the phone ignores a workout_health for a workout it does not hold).
            if (rejected) db.execute("DELETE FROM session_health WHERE session_id = ?", listOf(text(sessionId)))
            db.execute("DELETE FROM outbox WHERE session_id = ?", listOf(text(sessionId)))
            db.execute("DELETE FROM events WHERE session_id = ?", listOf(text(sessionId)))
            db.execute("DELETE FROM applied_commands WHERE session_id = ?", listOf(text(sessionId)))
            db.execute(
                "UPDATE sessions SET delivery = ? WHERE session_id = ?",
                listOf(text(if (rejected) "rejected" else "delivered"), text(sessionId)))
            db.execute("UPDATE activities SET delivery = ? WHERE id = ?", listOf(text(if (rejected) "rejected" else "delivered"), text(sessionId)))
            if (rejected) AckEffect.Rejected(sessionId) else AckEffect.Delivered(sessionId)
        }

    /**
     * Keeps the heart rate and calories of a finished workout next to its session (stage 3b).
     * `message` must be a `workout_health`; a second save for the session replaces the first.
     * [endedAtMs] starts the 7-day retention.
     */
    fun saveWorkoutHealth(sessionId: String, accountKey: String, message: WatchMessage, endedAtMs: Long) {
        if (message.body !is WatchMessageBody.WorkoutHealth) throw ContractException("invalid_value")
        db.execute(
            "INSERT OR REPLACE INTO session_health(session_id, account_key, message_id, message_json, ended_at_ms) VALUES(?,?,?,?,?)",
            listOf(text(sessionId), text(accountKey), text(message.messageId.lowercase()), text(message.encode()), int(endedAtMs)))
    }

    /** `accountKey`'s series whose completed workout the phone has acked as stored or duplicate, oldest first. */
    fun pendingWorkoutHealth(accountKey: String, limit: Int): List<WatchMessage> =
        decodeAll(
            db.query(
                "SELECT h.message_json FROM session_health h " +
                    "WHERE h.account_key = ? AND (EXISTS (SELECT 1 FROM sessions s WHERE s.session_id = h.session_id AND s.account_key = h.account_key AND s.delivery = 'delivered') " +
                    "OR EXISTS (SELECT 1 FROM activities a WHERE a.id = h.session_id AND a.account_key = h.account_key AND a.delivery = 'delivered')) ORDER BY h.rowid LIMIT ?",
                listOf(text(accountKey), int(limit))))

    /** The account a stored series belongs to, null when no series has that message id. */
    fun queuedWorkoutHealthAccountKey(messageId: String): String? =
        db.query("SELECT account_key FROM session_health WHERE message_id = ?", listOf(text(messageId.lowercase())))
            .firstOrNull()?.let { textAt(it, 0) }

    /** `queued`, `delivered` or `rejected`; null before the workout is queued. */
    fun delivery(sessionId: String): String? =
        db.query("SELECT delivery FROM sessions WHERE session_id = ? UNION ALL SELECT delivery FROM activities WHERE id = ?", listOf(text(sessionId), text(sessionId))).firstOrNull()?.let { textAt(it, 0) }

    /** Every stored event of a session in sequence order, whatever its status. */
    fun events(sessionId: String): List<WorkoutEventV2> =
        db.query("SELECT json FROM events WHERE session_id = ? ORDER BY sequence", listOf(text(sessionId))).mapNotNull { row ->
            textAt(row, 0)?.let { runCatching { WorkoutEventV2.decode(it) }.getOrNull() }
        }

    /** The account key of a queued completed workout, null when it is not queued. */
    fun queuedCompletedAccountKey(messageId: String): String? =
        db.query(
            "SELECT account_key FROM outbox WHERE message_id = ? AND type = 'completed_workout'",
            listOf(text(messageId.lowercase())),
        ).firstOrNull()?.let { textAt(it, 0) }

    /** Sessions of `accountKey` that were completed but whose workout was never queued (the app stopped between the two steps of finishing). */
    fun sessionsAwaitingQueue(accountKey: String): List<String> =
        db.query(
            "SELECT session_id FROM sessions WHERE account_key = ? AND status = 'completed' AND delivery IS NULL ORDER BY rowid",
            listOf(text(accountKey)),
        ).mapNotNull { textAt(it, 0) }

    /** The same, for every account. Queueing needs no binding; only sending does. */
    fun allSessionsAwaitingQueue(): List<SessionAccount> =
        db.query(
            "SELECT session_id, account_key FROM sessions WHERE status = 'completed' AND delivery IS NULL ORDER BY rowid",
        ).mapNotNull { row -> SessionAccount(textAt(row, 0) ?: return@mapNotNull null, textAt(row, 1) ?: return@mapNotNull null) }

    /** Active or paused sessions of every account, oldest first: a launch abandons the ones no bound account owns. */
    fun activeSessionAccounts(): List<SessionAccount> =
        db.query(
            "SELECT session_id, account_key FROM sessions WHERE status IN ('active','paused') ORDER BY rowid",
        ).mapNotNull { row -> SessionAccount(textAt(row, 0) ?: return@mapNotNull null, textAt(row, 1) ?: return@mapNotNull null) }

    /** Queued completed workouts, split by whether they belong to `boundKey`. */
    fun waitingCounts(boundKey: String?): WaitingCounts {
        var mine = 0
        var other = 0
        for (row in db.query("SELECT account_key FROM outbox WHERE type = 'completed_workout'")) {
            val key = textAt(row, 0) ?: continue
            if (boundKey != null && key == boundKey) mine += 1 else other += 1
        }
        return WaitingCounts(mine, other)
    }

    /** Saves the template. With `commandId` the phone command that asked for it is recorded in the same transaction. */
    fun saveTemplate(sessionId: String, json: String, commandId: String? = null) {
        db.transaction {
            db.execute("UPDATE sessions SET template_json = ? WHERE session_id = ?", listOf(text(json), text(sessionId)))
            if (commandId != null) insertCommand(sessionId, commandId, "applied", null)
        }
    }

    fun template(sessionId: String): String? =
        db.query("SELECT template_json FROM sessions WHERE session_id = ?", listOf(text(sessionId))).firstOrNull()?.let { textAt(it, 0) }

    /** Removes the acknowledged message; acknowledging twice does nothing. */
    fun acknowledge(messageId: String) {
        db.execute("DELETE FROM outbox WHERE message_id = ?", listOf(text(messageId.lowercase())))
    }

    /** Queues a completed workout for the phone. */
    fun saveCompleted(message: WatchMessage) {
        db.transaction { enqueue(message) }
    }

    /** Remembers which account the phone is signed in as (one row). The caller clears the previous account first when the key changes. */
    fun saveBinding(message: WatchMessage) {
        val body = message.body as? WatchMessageBody.AccountBinding ?: throw ContractException("invalid_value")
        val sentAtMs = WatchTimestamp.milliseconds(message.sentAtUtc) ?: throw ContractException("invalid_value")
        db.execute(
            "INSERT OR REPLACE INTO binding(slot, account_key, unit, message_id, sent_at_ms) VALUES(1,?,?,?,?)",
            listOf(text(message.accountKey), text(body.unit), text(message.messageId.lowercase()), int(sentAtMs)))
    }

    /** The stored binding with the id and send time of the message it came from. */
    fun bindingState(): BindingState? {
        val row = db.query("SELECT account_key, message_id, sent_at_ms FROM binding WHERE slot = 1").firstOrNull() ?: return null
        return BindingState(textAt(row, 0) ?: return null, textAt(row, 1) ?: return null, intAt(row, 2) ?: return null)
    }

    /** When the phone last told the watch `key` was cleared, if ever. A binding sent before that is stale and must not be applied. */
    fun clearedAt(key: String): Long? =
        db.query("SELECT sent_at_ms FROM cleared WHERE account_key = ?", listOf(text(key))).firstOrNull()?.let { intAt(it, 0) }

    /** Remembers a clear, keeping the newest time seen for the key. */
    fun recordCleared(key: String, sentAtMs: Long) {
        db.execute(
            "INSERT INTO cleared(account_key, sent_at_ms) VALUES(?,?) " +
                "ON CONFLICT(account_key) DO UPDATE SET sent_at_ms = MAX(sent_at_ms, excluded.sent_at_ms)",
            listOf(text(key), int(sentAtMs)))
    }

    /** Remembers when the watch last stored phone data. Only the time is kept; it holds no health values. */
    fun recordReceived(atMs: Long) {
        db.execute("INSERT OR REPLACE INTO link_state(slot, last_received_ms) VALUES(1,?)", listOf(int(atMs)))
    }

    fun lastReceivedMs(): Long? =
        db.query("SELECT last_received_ms FROM link_state WHERE slot = 1").firstOrNull()?.let { intAt(it, 0) }

    /** Deletes every health snapshot that is not for `localDate`. */
    fun purgeHealth(exceptLocalDate: String) {
        db.execute("DELETE FROM health WHERE local_date != ?", listOf(text(exceptLocalDate)))
    }

    fun binding(): Binding? {
        val row = db.query("SELECT account_key, unit FROM binding WHERE slot = 1").firstOrNull() ?: return null
        return Binding(textAt(row, 0) ?: return null, textAt(row, 1) ?: return null)
    }

    fun savePlans(message: WatchMessage) {
        if (message.body !is WatchMessageBody.PlansSnapshot) throw ContractException("invalid_value")
        db.execute(
            "INSERT OR REPLACE INTO plans(account_key, json) VALUES(?,?)", listOf(text(message.accountKey), text(message.encode())))
    }

    fun plans(accountKey: String): WatchMessage? =
        db.query("SELECT json FROM plans WHERE account_key = ?", listOf(text(accountKey))).firstOrNull()
            ?.let { textAt(it, 0) }?.let { WatchMessage.decode(it) }

    fun saveHealth(message: WatchMessage) {
        val body = message.body as? WatchMessageBody.HealthSnapshot ?: throw ContractException("invalid_value")
        db.transaction {
            db.execute("DELETE FROM health WHERE local_date != ?", listOf(text(body.localDate)))
            db.execute(
                "INSERT OR REPLACE INTO health(account_key, local_date, json) VALUES(?,?,?)",
                listOf(text(message.accountKey), text(body.localDate), text(message.encode())))
            saveStepsBaseline(message.accountKey, body)
        }
    }

    /**
     * Takes the watch's passive steps now as the baseline for this phone count, so the complications
     * add only the steps the watch records after it. The baseline is the latest passive batch, which
     * may be a few minutes older than the phone's `as_of_utc` (contract README). The same
     * `as_of_utc` sent again keeps the first baseline; without passive steps for that account and
     * date there is none yet, and the next batch with steps takes it ([savePassive]).
     */
    private fun saveStepsBaseline(accountKey: String, body: WatchMessageBody.HealthSnapshot) {
        val asOf = HealthJson.string(body.raw["as_of_utc"]) ?: return
        val steps = db.query(
            "SELECT steps FROM passive_today WHERE slot = 1 AND account_key = ? AND local_date = ?",
            listOf(text(accountKey), text(body.localDate)),
        ).firstOrNull()?.let { intAt(it, 0) } ?: return
        recordBaseline(accountKey, body.localDate, asOf, steps)
    }

    /** Stores [steps] as the baseline for [asOf] unless that account and date already has one for it. */
    private fun recordBaseline(accountKey: String, localDate: String, asOf: String, steps: Long) {
        val stored = db.query(
            "SELECT phone_as_of_utc FROM passive_baseline WHERE slot = 1 AND account_key = ? AND local_date = ?",
            listOf(text(accountKey), text(localDate)),
        ).firstOrNull()?.let { textAt(it, 0) }
        if (stored == asOf) return
        db.execute(
            "INSERT OR REPLACE INTO passive_baseline(slot, account_key, local_date, phone_as_of_utc, steps) VALUES(1,?,?,?,?)",
            listOf(text(accountKey), text(localDate), text(asOf), int(steps)))
    }

    /** The `as_of_utc` of the stored phone snapshot for that account and date, without purging other dates. */
    private fun storedHealthAsOf(accountKey: String, localDate: String): String? {
        val json = db.query(
            "SELECT json FROM health WHERE account_key = ? AND local_date = ?",
            listOf(text(accountKey), text(localDate)),
        ).firstOrNull()?.let { textAt(it, 0) } ?: return null
        val body = runCatching { WatchMessage.decode(json) }.getOrNull()?.body as? WatchMessageBody.HealthSnapshot ?: return null
        return HealthJson.string(body.raw["as_of_utc"])
    }

    /**
     * Today's snapshot only. Health values are cleared at local midnight (ADR-0012), so rows for any
     * other date are deleted here, on read and on save, and are never returned.
     */
    fun health(accountKey: String, forLocalDate: String): WatchMessage? {
        purgeHealth(forLocalDate)
        return db.query(
            "SELECT json FROM health WHERE account_key = ? AND local_date = ?",
            listOf(text(accountKey), text(forLocalDate)),
        ).firstOrNull()?.let { textAt(it, 0) }?.let { WatchMessage.decode(it) }
    }

    /**
     * Stores today's passive values for the bound account: given values replace the stored ones, a
     * null keeps the other stored value for the same account and date, and another account or
     * date starts a fresh row. Returns false, storing nothing, when [accountKey] is not bound or the
     * stored row is for a later local date (a late batch for an earlier day). When today's phone
     * snapshot for that account has an `as_of_utc` without a baseline, the baseline is taken in the
     * same transaction.
     */
    fun savePassive(accountKey: String, localDate: String, steps: Int?, bpm: Int?, bpmAtMs: Long?): Boolean = db.transaction {
        if (binding()?.accountKey != accountKey) return@transaction false
        // A late batch for an earlier day never replaces a later day's row.
        val stored = db.query("SELECT local_date FROM passive_today WHERE slot = 1").firstOrNull()?.let { textAt(it, 0) }
        if (stored != null && stored > localDate) return@transaction false
        val old = db.query(
            "SELECT steps, bpm, bpm_at_ms FROM passive_today WHERE slot = 1 AND account_key = ? AND local_date = ?",
            listOf(text(accountKey), text(localDate)),
        ).firstOrNull()
        val oldSteps = old?.let { intAt(it, 0) }
        val newSteps = steps?.toLong() ?: oldSteps
        val heart = if (bpm != null && bpmAtMs != null) bpm.toLong() to bpmAtMs else old?.let { intAt(it, 1) to intAt(it, 2) }
        // The phone's count arrived before any passive steps (the usual morning order): this batch
        // takes the baseline. The steps stored before it if any, else its own (undercounts the
        // steps of this first batch, never counts them twice).
        val baselineSteps = oldSteps ?: steps?.toLong()
        if (baselineSteps != null) {
            storedHealthAsOf(accountKey, localDate)?.let { recordBaseline(accountKey, localDate, it, baselineSteps) }
        }
        db.execute(
            "INSERT OR REPLACE INTO passive_today(slot, account_key, local_date, steps, bpm, bpm_at_ms) VALUES(1,?,?,?,?,?)",
            listOf(text(accountKey), text(localDate), nullableInt(newSteps), nullableInt(heart?.first), nullableInt(heart?.second)))
        true
    }

    /**
     * Today's passive values of [accountKey] with their steps baseline; rows for another date are
     * deleted first and never returned.
     */
    fun passiveToday(accountKey: String, localDate: String): PassiveToday? {
        db.execute("DELETE FROM passive_today WHERE local_date != ?", listOf(text(localDate)))
        db.execute("DELETE FROM passive_baseline WHERE local_date != ?", listOf(text(localDate)))
        val row = db.query(
            "SELECT steps, bpm, bpm_at_ms FROM passive_today WHERE slot = 1 AND account_key = ? AND local_date = ?",
            listOf(text(accountKey), text(localDate)),
        ).firstOrNull() ?: return null
        val baseline = db.query(
            "SELECT phone_as_of_utc, steps FROM passive_baseline WHERE slot = 1 AND account_key = ? AND local_date = ?",
            listOf(text(accountKey), text(localDate)),
        ).firstOrNull()?.let { b ->
            val asOf = textAt(b, 0)
            val steps = intAt(b, 1)
            if (asOf != null && steps != null) StepsBaseline(asOf, steps.toInt()) else null
        }
        return PassiveToday(accountKey, localDate, intAt(row, 0)?.toInt(), intAt(row, 1)?.toInt(), intAt(row, 2), baseline)
    }

    /**
     * The session the Resume complication shows for [accountKey]: this watch's active or paused
     * workout (`workout_started` name and time), else the phone workout this watch follows (a
     * follower row for the same account and session; its `session_state` name and start), else an
     * active or paused activity, else null.
     */
    fun complicationSession(accountKey: String): SessionLine? {
        activeSession(accountKey)?.events?.firstNotNullOfOrNull { it as? WorkoutEventV2.WorkoutStarted }?.let { started ->
            WatchTimestamp.instant(started.header.occurredAtUtc)?.let { return SessionLine(started.payload.name, it) }
        }
        val phone = phoneState(accountKey)?.body as? WatchMessageBody.SessionState
        val follows = follower()?.let { it.accountKey == accountKey && it.sessionId == phone?.sessionId?.lowercase() } == true
        if (phone != null && follows && PhoneStateOrder.value(phone, "status") in setOf("active", "paused")) {
            val name = (phone.raw["name"] as? JsonPrimitive)?.content
            val started = (phone.raw["started_at_utc"] as? JsonPrimitive)?.content?.let(WatchTimestamp::instant)
            if (name != null && started != null) return SessionLine(name, started)
        }
        return activeActivity(accountKey)?.let { SessionLine(it.name, Instant.ofEpochMilli(it.session.startedAtMillis)) }
    }

    /**
     * Drops the plans, health snapshot, passive values and binding for `key`. With `wipeUnsent` (account deletion
     * only) it also drops that key's sessions, events and queue.
     */
    fun clearAccount(key: String, wipeUnsent: Boolean) {
        routePointTotal = null
        db.transaction {
            db.execute("DELETE FROM follower WHERE account_key = ? AND EXISTS (SELECT 1 FROM phone_live WHERE account_key = ?)", listOf(text(key), text(key)))
            db.execute("DELETE FROM phone_live WHERE account_key = ?", listOf(text(key)))
            db.execute("DELETE FROM plans WHERE account_key = ?", listOf(text(key)))
            db.execute("DELETE FROM health WHERE account_key = ?", listOf(text(key)))
            db.execute("DELETE FROM passive_today WHERE account_key = ?", listOf(text(key)))
            db.execute("DELETE FROM passive_baseline WHERE account_key = ?", listOf(text(key)))
            db.execute("DELETE FROM session_health WHERE account_key = ?", listOf(text(key)))
            // The received time belongs to the bound account, so it goes with it.
            db.execute("DELETE FROM link_state WHERE EXISTS (SELECT 1 FROM binding WHERE account_key = ?)", listOf(text(key)))
            db.execute("DELETE FROM binding WHERE account_key = ?", listOf(text(key)))
            db.execute("DELETE FROM applied_commands WHERE session_id IN (SELECT id FROM activities WHERE account_key=? AND (phase='DISCARDED' OR delivery IN ('delivered','rejected') OR ?=1))", listOf(text(key), int(if (wipeUnsent) 1 else 0)))
            // Summary ACK is not a route ACK. Without route transfer, keep the only copy quarantined on sign-out.
            db.execute("DELETE FROM activity_route_points WHERE account_key = ? AND ?=1", listOf(text(key), int(if (wipeUnsent) 1 else 0)))
            routePointTotal = null
            db.execute("DELETE FROM activity_route_breaks WHERE activity_id IN (SELECT id FROM activities WHERE account_key = ? AND ?=1)", listOf(text(key), int(if (wipeUnsent) 1 else 0)))
            db.execute("DELETE FROM activities WHERE account_key = ? AND (phase = 'DISCARDED' OR delivery IN ('delivered','rejected')) AND NOT EXISTS (SELECT 1 FROM activity_route_points WHERE activity_id=activities.id)", listOf(text(key)))
            if (!wipeUnsent) return@transaction
            db.execute("DELETE FROM activities WHERE account_key = ?", listOf(text(key)))
            db.execute("DELETE FROM events WHERE session_id IN (SELECT session_id FROM sessions WHERE account_key = ?)", listOf(text(key)))
            db.execute("DELETE FROM applied_commands WHERE session_id IN (SELECT session_id FROM sessions WHERE account_key = ?)", listOf(text(key)))
            db.execute("DELETE FROM sessions WHERE account_key = ?", listOf(text(key)))
            db.execute("DELETE FROM follower WHERE account_key = ?", listOf(text(key)))
            db.execute("DELETE FROM outbox WHERE account_key = ?", listOf(text(key)))
        }
    }

    /**
     * Drops a binding the phone has not refreshed for `maxSilenceDays`, deletes heart rate series
     * of workouts that ended more than [maxSeriesDays] ago, and keeps only the newest
     * `maxTombstones` clear tombstones. Returns true when the binding was dropped. Nothing is
     * dropped while a workout is active or paused, and unsent workouts are never dropped. The
     * binding's send time becomes the account's tombstone, so a replay of the old application
     * context is ignored and is never removed by the cap of the same call. Tombstones are capped
     * by count, never by age, because the watch replays the last application context on launch.
     */
    fun pruneStale(nowMs: Long, maxSilenceDays: Int = 90, maxTombstones: Int = 20, maxSeriesDays: Int = 7): Boolean =
        db.transaction {
            db.execute(
                "DELETE FROM session_health WHERE ended_at_ms < ?",
                listOf(int(nowMs - maxSeriesDays.toLong() * 86_400_000L)))
            var dropped = false
            var droppedKey = ""
            val binding = bindingState()
            val received = lastReceivedMs()
            if (binding != null && received != null && received < nowMs - maxSilenceDays.toLong() * 86_400_000L) {
                val busy = db.query(
                    "SELECT 1 FROM sessions WHERE account_key = ? AND status IN ('active','paused') " +
                        "UNION SELECT 1 FROM follower WHERE account_key = ? " +
                        "UNION SELECT 1 FROM activities WHERE account_key = ? AND phase IN ('ACTIVE','PAUSED') LIMIT 1",
                    listOf(text(binding.accountKey), text(binding.accountKey), text(binding.accountKey)))
                if (busy.isEmpty()) {
                    recordCleared(binding.accountKey, binding.sentAtMs)
                    clearAccount(binding.accountKey, wipeUnsent = false)
                    dropped = true
                    droppedKey = binding.accountKey
                }
            }
            // The tombstone just written may be older than the others (it carries the binding's
            // send time), so it is kept and the newest others fill the rest of the cap.
            db.execute(
                "DELETE FROM cleared WHERE account_key != ? AND account_key NOT IN " +
                    "(SELECT account_key FROM cleared WHERE account_key != ? ORDER BY sent_at_ms DESC, account_key LIMIT ?)",
                listOf(text(droppedKey), text(droppedKey), int(if (dropped) maxTombstones - 1 else maxTombstones)))
            dropped
        }

    /**
     * `accountKey`'s newest active or paused session with its events, replayed state and the phone
     * command ids already applied. Another account's session is never returned.
     */

    private val activityColumns = "id,account_key,offset_minutes,sequence,kind,indoor,started_ms,phase,updated_ms,paused_ms,paused_at_ms,ended_ms,distance_m,moving_s"

    private fun activityRow(row: List<SqlValue>): ActivityRow = ActivityRow(
        checkNotNull(textAt(row, 0)), checkNotNull(textAt(row, 1)),
        checkNotNull(intAt(row, 2)).toInt(), checkNotNull(intAt(row, 3)).toInt(),
        ActivitySession.restore(
            ActivityKind.valueOf(checkNotNull(textAt(row, 4))), intAt(row, 5) == 1L,
            checkNotNull(intAt(row, 6)), ActivityPhase.valueOf(checkNotNull(textAt(row, 7))),
            checkNotNull(intAt(row, 8)), checkNotNull(intAt(row, 9)), intAt(row, 10), intAt(row, 11),
            intAt(row, 12)?.toInt(), intAt(row, 13)?.toInt(),
        ),
    )

    fun activeActivity(accountKey: String): ActivityRow? =
        db.query("SELECT $activityColumns FROM activities WHERE account_key = ? AND phase IN ('ACTIVE','PAUSED') LIMIT 1",
            listOf(text(accountKey))).firstOrNull()?.let(::activityRow)

    fun activityById(accountKey: String, id: String): ActivityRow? =
        db.query("SELECT $activityColumns FROM activities WHERE account_key=? AND id=?", listOf(text(accountKey), text(id)))
            .firstOrNull()?.let(::activityRow)

    /** Remote command and lifecycle change share one transaction. Repeated commands keep the original result. */
    fun applyActivityCommand(message: WatchMessage, atMillis: Long): ActivityRow? = db.transaction {
        val command = (message.body as? WatchMessageBody.SessionCommandBody)?.command ?: return@transaction null
        val key = binding()?.accountKey ?: return@transaction null
        if (key != message.accountKey) return@transaction null
        val row = activityById(key, command.sessionId) ?: return@transaction null
        val id = command.commandId.lowercase()
        if (commandResult(row.id, id) != null) return@transaction row
        val now = maxOf(atMillis, row.session.lastUpdatedAtMillis)
        val next = try {
            when (command.command) {
                "pause" -> row.session.pause(now)
                "resume" -> row.session.resume(now)
                "finish" -> row.session.finish(now)
                "discard" -> row.session.discard(now)
                else -> null
            }
        } catch (_: IllegalArgumentException) { null }
        if (next == null || command.set != null || command.exerciseId != null || command.restSeconds != null) {
            recordCommand(row.id, id, "rejected", "not_allowed")
            return@transaction row
        }
        val saved = updateActivity(row, next)
        recordCommand(row.id, id, "applied", null)
        saved
    }

    fun completedActivities(accountKey: String): List<ActivityRow> =
        db.query("SELECT $activityColumns FROM activities WHERE account_key = ? AND phase = 'COMPLETED' ORDER BY ended_ms DESC",
            listOf(text(accountKey))).map(::activityRow)

    fun startActivity(id: String, kind: ActivityKind, indoor: Boolean, atMillis: Long, offsetMinutes: Int): ActivityRow =
        db.transaction {
            val key = binding()?.accountKey ?: throw JournalException("no binding")
            require(offsetMinutes in -840..840)
            require(activeActivity(key) == null && activeSession(key) == null && follower() == null)
            val row = ActivityRow(id, key, offsetMinutes, 1, ActivitySession.start(kind, indoor, atMillis))
            // Validate identifiers and all other contract fields before committing a new session.
            ActivityMessages.live(row.session, id, row.name, key, makeId(), atMillis, row.sequence)
            db.execute("INSERT INTO activities($activityColumns) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?)", activityValues(row))
            row
        }

    private fun nullableInt(value: Long?): SqlValue = value?.let(::int) ?: SqlValue.Null

    private fun activityValues(row: ActivityRow): List<SqlValue> {
        val a = row.session
        return listOf(text(row.id), text(row.accountKey), int(row.offsetMinutes), int(row.sequence),
            text(a.kind.name), int(if (a.indoor) 1 else 0), int(a.startedAtMillis), text(a.phase.name),
            int(a.lastUpdatedAtMillis), int(a.pausedMillis), nullableInt(a.pausedAtMillis),
            nullableInt(a.endedAtMillis), nullableInt(a.distanceMeters?.toLong()), nullableInt(a.movingSeconds?.toLong()))
    }

    /** Checkpoint and completed outbox are committed in the same transaction; stale callers cannot overwrite. */
    fun updateActivity(previous: ActivityRow, next: ActivitySession): ActivityRow = db.transaction {
        require(binding()?.accountKey == previous.accountKey)
        require(activeActivity(previous.accountKey) == previous)
        val old = previous.session
        require(next.kind == old.kind && next.indoor == old.indoor && next.startedAtMillis == old.startedAtMillis)
        require(next.lastUpdatedAtMillis >= old.lastUpdatedAtMillis)
        val expected = when (next.phase) {
            ActivityPhase.ACTIVE -> if (old.phase == ActivityPhase.PAUSED) old.resume(next.lastUpdatedAtMillis)
                else old.measure(next.distanceMeters, next.movingSeconds, next.lastUpdatedAtMillis)
            ActivityPhase.PAUSED -> old.pause(next.lastUpdatedAtMillis)
            ActivityPhase.COMPLETED -> old.finish(next.lastUpdatedAtMillis)
            ActivityPhase.DISCARDED -> old.discard(next.lastUpdatedAtMillis)
        }
        require(next == expected)
        if (next == old) return@transaction previous
        val row = previous.copy(sequence = previous.sequence + 1, session = next)
        val values = activityValues(row)
        db.execute("UPDATE activities SET account_key=?,offset_minutes=?,sequence=?,kind=?,indoor=?,started_ms=?,phase=?,updated_ms=?,paused_ms=?,paused_at_ms=?,ended_ms=?,distance_m=?,moving_s=? WHERE id=?",
            values.drop(1) + values.first())
        if (old.phase == ActivityPhase.PAUSED && next.phase == ActivityPhase.ACTIVE) {
            breakActivityRoute(row.id, row.accountKey, next.lastUpdatedAtMillis)
        }
        if (next.phase == ActivityPhase.DISCARDED) {
            db.execute("DELETE FROM activity_route_points WHERE activity_id=? AND account_key=?", listOf(text(row.id), text(row.accountKey)))
            routePointTotal = null
        }
        if (next.phase == ActivityPhase.DISCARDED || next.phase == ActivityPhase.COMPLETED) {
            db.execute("DELETE FROM activity_route_breaks WHERE activity_id=?", listOf(text(row.id)))
        }
        if (next.phase == ActivityPhase.COMPLETED) {
            val message = ActivityMessages.completed(next, row.id, row.name, row.accountKey, makeId(),
                next.lastUpdatedAtMillis, row.sequence, row.offsetMinutes)
            enqueue(message, row.id)
            db.execute("UPDATE activities SET delivery='queued' WHERE id=?", listOf(text(row.id)))
            // The existing Android health inbox owns the one platform workout write.
            if (next.lastUpdatedAtMillis > next.startedAtMillis) {
                val health = WatchMessage(makeId(), Instant.ofEpochMilli(next.lastUpdatedAtMillis).toString(), row.accountKey,
                    WatchMessageBody.WorkoutHealth(row.id, Instant.ofEpochMilli(next.startedAtMillis).toString(),
                        Instant.ofEpochMilli(next.lastUpdatedAtMillis).toString(), emptyList(), null))
                saveWorkoutHealth(row.id, row.accountKey, WatchMessage.decode(health.encode()), next.lastUpdatedAtMillis)
            }
        }
        row
    }

    /** A route is local only; neither the summary outbox nor live state contains points or hashes. */
    fun breakActivityRoute(id: String, key: String, atMillis: Long) {
        if (binding()?.accountKey != key || activeActivity(key)?.id != id) return
        db.execute("INSERT OR REPLACE INTO activity_route_breaks(activity_id,min_ms) VALUES(?,?)", listOf(text(id), int(atMillis)))
    }

    /** Returns false on invalid samples; capacity throws so the UI can report incomplete capture. */
    fun appendActivityRoutePoint(id: String, key: String, point: RoutePoint, sampleMillis: Long, nowMillis: Long): Boolean = db.transaction {
        val row = activeActivity(key) ?: return@transaction false
        if (binding()?.accountKey != key || row.id != id || row.session.indoor || row.session.phase != ActivityPhase.ACTIVE) return@transaction false
        val elapsed = sampleMillis - row.session.startedAtMillis
        if (elapsed < 0 || sampleMillis > nowMillis || elapsed / 100 != point.elapsedDeciseconds.toLong() ||
            point.elapsedDeciseconds !in 0..ActivityRoutePacket.MAX_ELAPSED ||
            point.latitudeE7 !in -900_000_000..900_000_000 || point.longitudeE7 !in -1_800_000_000..1_800_000_000 ||
            point.accuracyDecimetres !in 0..250) return@transaction false
        val boundary = db.query("SELECT min_ms FROM activity_route_breaks WHERE activity_id=?", listOf(text(id))).firstOrNull()?.let { intAt(it, 0) }
        if (boundary != null && sampleMillis < boundary) return@transaction false
        val last = db.query("SELECT ordinal,segment,elapsed FROM activity_route_points WHERE activity_id=? AND account_key=? ORDER BY ordinal DESC LIMIT 1", listOf(text(id), text(key))).firstOrNull()
        val lastElapsed = last?.let { intAt(it, 2) }
        if (lastElapsed != null && point.elapsedDeciseconds.toLong() <= lastElapsed) return@transaction false
        val ordinal = (last?.let { intAt(it, 0) } ?: -1) + 1
        val segment = if (last == null) 0L else checkNotNull(intAt(last, 1)) +
            if (boundary != null || point.elapsedDeciseconds.toLong() - checkNotNull(lastElapsed) > 300) 1L else 0L
        // Counted once, then tracked: a COUNT(*) per GPS point grows with every stored route.
        val total = routePointTotal
            ?: checkNotNull(intAt(db.query("SELECT COUNT(*) FROM activity_route_points").single(), 0))
        routePointTotal = null
        if (ordinal >= ActivityRoutePacket.MAX_POINTS || segment >= ActivityRoutePacket.MAX_SEGMENTS || total >= 1_000_000) throw JournalException("route_capacity")
        db.execute("INSERT INTO activity_route_points(account_key,activity_id,ordinal,segment,lat,lon,elapsed,accuracy) VALUES(?,?,?,?,?,?,?,?)",
            listOf(text(key), text(id), int(ordinal), int(segment), int(point.latitudeE7), int(point.longitudeE7), int(point.elapsedDeciseconds), int(point.accuracyDecimetres)))
        db.execute("DELETE FROM activity_route_breaks WHERE activity_id=?", listOf(text(id)))
        // Set only once the writes succeeded; a rollback of an outer transaction can leave it one
        // too high, which only makes the cap slightly early.
        routePointTotal = total + 1
        true
    }

    /** Rows in `activity_route_points`, or null when unknown. Every delete of points resets it. */
    @Volatile
    private var routePointTotal: Long? = null

    /**
     * The phone deleted these watch-recorded workouts (`deleted_workouts`): drop their local routes,
     * and the summary rows the phone already received. A summary still waiting for the phone stays
     * until its ack. Returns how many routes or rows were removed; nothing for an unbound `key`.
     */
    fun applyDeletedWorkouts(key: String, ids: List<String>): Int {
        if (ids.isEmpty()) return 0
        routePointTotal = null
        return db.transaction {
            if (binding()?.accountKey != key) return@transaction 0
            var changed = 0
            for (raw in ids) {
                val id = text(raw.lowercase())
                val points = db.execute("DELETE FROM activity_route_points WHERE account_key=? AND activity_id=?", listOf(text(key), id))
                db.execute("DELETE FROM activity_route_breaks WHERE activity_id=? AND NOT EXISTS (SELECT 1 FROM activities WHERE id=? AND phase IN ('ACTIVE','PAUSED'))", listOf(id, id))
                val done = "account_key=? AND id=? AND phase='COMPLETED' AND delivery IN ('delivered','rejected')"
                db.execute("DELETE FROM applied_commands WHERE session_id IN (SELECT id FROM activities WHERE $done)", listOf(text(key), id))
                val rows = db.execute("DELETE FROM activities WHERE $done", listOf(text(key), id))
                if (points > 0 || rows > 0) changed += 1
            }
            changed
        }
    }

    /**
     * Another account signed in on the phone: drop the routes earlier accounts left on this watch
     * after signing out, with their summary rows the phone already received. A route whose summary
     * has not reached the phone yet, or whose activity is still running, stays with its account:
     * on Wear it is the only copy.
     */
    fun forgetOtherAccountRoutes(key: String) {
        db.transaction {
            val done = "account_key != ? AND (phase = 'DISCARDED' OR (phase = 'COMPLETED' AND delivery IN ('delivered','rejected')))"
            db.execute("DELETE FROM activity_route_points WHERE account_key != ? AND activity_id NOT IN " +
                "(SELECT id FROM activities WHERE account_key != ? AND NOT ($done))", listOf(text(key), text(key), text(key)))
            db.execute("DELETE FROM activity_route_breaks WHERE activity_id IN (SELECT id FROM activities WHERE $done)", listOf(text(key)))
            db.execute("DELETE FROM applied_commands WHERE session_id IN (SELECT id FROM activities WHERE $done)", listOf(text(key)))
            db.execute("DELETE FROM activities WHERE $done", listOf(text(key)))
        }
        routePointTotal = null
    }

    /** Explicit user deletion frees local route capacity without changing the workout summary. */
    fun deleteLocalActivityRoute(key: String, id: String): Boolean = db.transaction {
        if (binding()?.accountKey != key || activityById(key, id)?.session?.phase != ActivityPhase.COMPLETED) return@transaction false
        routePointTotal = null
        db.execute("DELETE FROM activity_route_points WHERE account_key=? AND activity_id=?", listOf(text(key), text(id)))
        routePointTotal = null
        true
    }

    fun completedActivityRoute(key: String, id: String): List<List<RoutePoint>> {
        if (binding()?.accountKey != key || activityById(key, id)?.session?.phase != ActivityPhase.COMPLETED) return emptyList()
        return db.query("SELECT segment,lat,lon,elapsed,accuracy FROM activity_route_points WHERE account_key=? AND activity_id=? ORDER BY ordinal", listOf(text(key), text(id)))
            .groupBy { intAt(it, 0) }.values.map { segment ->
                segment.map { RoutePoint(checkNotNull(intAt(it, 1)).toInt(), checkNotNull(intAt(it, 2)).toInt(), checkNotNull(intAt(it, 3)).toInt(), checkNotNull(intAt(it, 4)).toInt()) }
            }
    }

    fun activeSession(accountKey: String): ActiveSession? {
        val rows = db.query(
            "SELECT session_id FROM sessions WHERE account_key = ? AND status IN ('active','paused') ORDER BY rowid DESC LIMIT 1",
            listOf(text(accountKey)))
        val sessionId = rows.firstOrNull()?.let { textAt(it, 0) } ?: return null
        val events = events(sessionId)
        val commands = db.query("SELECT command_id FROM applied_commands WHERE session_id = ?", listOf(text(sessionId)))
            .mapNotNull { textAt(it, 0) }.toSet()
        return ActiveSession(sessionId, events, WorkoutReplay.replay(events), commands)
    }
}
