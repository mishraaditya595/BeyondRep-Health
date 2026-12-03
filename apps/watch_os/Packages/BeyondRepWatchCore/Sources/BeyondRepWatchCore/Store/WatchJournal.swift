import Foundation
import CryptoKit
import CoreFoundation

/// What an applied `ack` did to a session.
public enum AckEffect: Equatable {
    case delivered(sessionId: String)
    case rejected(sessionId: String)
    /// The phone acked a `workout_link`: the link is settled (stored,
    /// duplicate or refused) and is not sent again.
    case linked(workoutId: String)
}

/// The workout the watch follows on the phone, so a relaunch mid-workout
/// recovers it. `phase` is `following`, or `finishing` once the phone said it
/// finished and the watch has yet to save the one `HKWorkout` and queue the link.
public struct FollowerRow: Equatable {
    public let sessionId: String
    public let accountKey: String
    public let joinedAtMs: Int64
    public let phase: String
}

public enum JournalError: Error, Equatable {
    case unknownSession
    case injectedFailure
}

/// The watch's durable store: event journal, outbound message queue (outbox),
/// session state, and the phone's plans and today's health snapshot. One
/// transaction per user action writes state and the outbound message together,
/// so after a crash both exist or neither does.
public final class WatchJournal {
    private let db: SQLiteDatabase
    private let clock: () -> Date
    private let makeId: () -> String

    /// Where a test makes `record` throw, to prove the transaction rolls back.
    enum FailurePoint: Equatable {
        /// After the event at this batch index is inserted, before its outbox row.
        case afterEventInsert(index: Int)
        case afterCompletedEnqueue
        case afterSessionUpsert
    }

    var failAt: FailurePoint?

    public init(
        url: URL, clock: @escaping () -> Date = Date.init,
        makeId: @escaping () -> String = { UUID().uuidString.lowercased() }
    ) throws {
        db = try SQLiteDatabase(url: url)
        self.clock = clock
        self.makeId = makeId
        try db.transaction {
            try db.execute("CREATE TABLE IF NOT EXISTS events(event_id TEXT PRIMARY KEY, session_id TEXT NOT NULL, sequence INTEGER NOT NULL, json TEXT NOT NULL)")
            try db.execute("CREATE TABLE IF NOT EXISTS outbox(message_id TEXT PRIMARY KEY, account_key TEXT NOT NULL, json TEXT NOT NULL, created_at TEXT NOT NULL)")
            try db.execute("CREATE TABLE IF NOT EXISTS sessions(session_id TEXT PRIMARY KEY, account_key TEXT NOT NULL, status TEXT NOT NULL, state_json TEXT NOT NULL)")
            try db.execute("CREATE TABLE IF NOT EXISTS plans(account_key TEXT PRIMARY KEY, json TEXT NOT NULL)")
            try db.execute("CREATE TABLE IF NOT EXISTS applied_commands(session_id TEXT NOT NULL, command_id TEXT NOT NULL, PRIMARY KEY(session_id, command_id))")
            try db.execute("CREATE TABLE IF NOT EXISTS health(account_key TEXT PRIMARY KEY, local_date TEXT NOT NULL, json TEXT NOT NULL)")
            // Version 3 adds the account binding, version 4 its message id and
            // send time plus per-account clear tombstones. Tables are created
            // only when missing and columns added only when absent, so an
            // older database keeps every row.
            try db.execute("CREATE TABLE IF NOT EXISTS binding(slot INTEGER PRIMARY KEY CHECK(slot = 1), account_key TEXT NOT NULL, unit TEXT NOT NULL, message_id TEXT NOT NULL DEFAULT '', sent_at_ms INTEGER NOT NULL DEFAULT 0)")
            let columns = try db.query("PRAGMA table_info(binding)").compactMap { (row: [SQLValue]) -> String? in
                guard row.count > 1, case .text(let name) = row[1] else { return nil }
                return name
            }
            if !columns.contains("sent_at_ms") {
                try db.execute("ALTER TABLE binding ADD COLUMN message_id TEXT NOT NULL DEFAULT ''")
                try db.execute("ALTER TABLE binding ADD COLUMN sent_at_ms INTEGER NOT NULL DEFAULT 0")
            }
            try db.execute("CREATE TABLE IF NOT EXISTS cleared(account_key TEXT PRIMARY KEY, sent_at_ms INTEGER NOT NULL)")
            // Version 5 adds when the watch last stored phone data (the sync line).
            try db.execute("CREATE TABLE IF NOT EXISTS link_state(slot INTEGER PRIMARY KEY CHECK(slot = 1), last_received_ms INTEGER NOT NULL)")
            // Version 6 adds the message type and session to the outbox, and the
            // delivery state and workout template to sessions.
            try Self.addColumn(db, table: "outbox", column: "type", definition: "TEXT NOT NULL DEFAULT ''")
            try Self.addColumn(db, table: "outbox", column: "session_id", definition: "TEXT NOT NULL DEFAULT ''")
            try Self.addColumn(db, table: "sessions", column: "delivery", definition: "TEXT")
            try Self.addColumn(db, table: "sessions", column: "template_json", definition: "TEXT")
            try Self.backfillOutbox(db)
            // Version 7 adds the result of each phone command (`applied` or
            // `rejected` with a reason) and when it was handled.
            try Self.addColumn(db, table: "applied_commands", column: "result", definition: "TEXT NOT NULL DEFAULT 'applied'")
            try Self.addColumn(db, table: "applied_commands", column: "reason", definition: "TEXT")
            try Self.addColumn(db, table: "applied_commands", column: "applied_at_ms", definition: "INTEGER NOT NULL DEFAULT 0")
            // Version 8 adds the workout the watch follows on the phone (one
            // row) and the links it owes the phone (one per phone workout, kept
            // after the ack so a link is never queued twice).
            try db.execute("CREATE TABLE IF NOT EXISTS follower(slot INTEGER PRIMARY KEY CHECK(slot = 1), session_id TEXT NOT NULL, account_key TEXT NOT NULL, joined_at_ms INTEGER NOT NULL, phase TEXT NOT NULL)")
            try db.execute("CREATE TABLE IF NOT EXISTS links(workout_id TEXT PRIMARY KEY, account_key TEXT NOT NULL, message_id TEXT NOT NULL, acked INTEGER NOT NULL DEFAULT 0)")
            // Version 9: independent activity checkpoint and completion receipt state.
            try db.execute("CREATE TABLE IF NOT EXISTS activity_sessions(session_id TEXT PRIMARY KEY, account_key TEXT NOT NULL, phase TEXT NOT NULL, revision INTEGER NOT NULL, state_json TEXT NOT NULL, delivery TEXT)")
            // Version 10: durable cleanup intent for the separate protected route archive.
            try db.execute("CREATE TABLE IF NOT EXISTS route_account_cleanup(account_key TEXT PRIMARY KEY, wipe INTEGER NOT NULL)")
            try db.setUserVersion(10)
        }
    }

    private static func addColumn(_ db: SQLiteDatabase, table: String, column: String, definition: String) throws {
        let names = try db.query("PRAGMA table_info(\(table))").compactMap { (row: [SQLValue]) -> String? in
            guard row.count > 1, case .text(let name) = row[1] else { return nil }
            return name
        }
        if !names.contains(column) {
            try db.execute("ALTER TABLE \(table) ADD COLUMN \(column) \(definition)")
        }
    }

    /// Rows written before version 6 have no type or session; fill them from
    /// their JSON so the filtered outbox sees them.
    private static func backfillOutbox(_ db: SQLiteDatabase) throws {
        let rows = try db.query("SELECT message_id, json FROM outbox WHERE type = ''")
        for row in rows {
            guard case .text(let id) = row[0], case .text(let text) = row[1],
                let object = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
                let type = object["type"] as? String
            else { continue }
            var sessionId = ""
            if let body = object["body"] as? [String: Any], let event = body["event"] as? [String: Any],
                let value = event["session_id"] as? String
            {
                sessionId = value
            }
            try db.execute(
                "UPDATE outbox SET type = ?, session_id = ? WHERE message_id = ?",
                [.text(type), .text(sessionId), .text(id)])
        }
    }

    private func encode(_ message: WatchMessage) throws -> String {
        String(decoding: try message.jsonData(), as: UTF8.self)
    }

    private func decode(_ text: String) throws -> WatchMessage {
        try WatchMessage(json: Data(text.utf8))
    }

    private func now() -> String { ISO8601DateFormatter().string(from: clock()) }

    private func enqueue(_ message: WatchMessage, sessionId: String = "") throws {
        var owner = sessionId
        if owner.isEmpty, case .workoutEvent(let event) = message.body { owner = event.header.sessionId }
        try db.execute(
            "INSERT OR IGNORE INTO outbox(message_id, account_key, json, created_at, type, session_id) VALUES(?,?,?,?,?,?)",
            [.text(message.messageId.lowercased()), .text(message.accountKey), .text(try encode(message)), .text(now()),
             .text(message.type), .text(owner)])
    }

    /// Stores the events (one session, in order), queues each for the phone and
    /// saves the session state in one transaction: if anything throws, nothing
    /// is written. An event id already stored is skipped; if every event is a
    /// repeat nothing changes. `commandId` (a phone command these events
    /// answer) is stored in the same transaction so a late duplicate is ignored
    /// after a restart. A `completed` message (the final workout) is queued in
    /// the same transaction.
    public func record(
        _ events: [WorkoutEventV2], sessionState: ReplayedWorkout, completed: WatchMessage? = nil,
        commandId: String? = nil, template: String? = nil
    ) throws {
        guard let sessionId = events.first?.header.sessionId else { return }
        try db.transaction {
            var accountKey: String?
            for case .workoutStarted(_, let payload) in events { accountKey = payload.accountKey }
            if accountKey == nil {
                let rows = try db.query("SELECT account_key FROM sessions WHERE session_id = ?", [.text(sessionId)])
                guard case .text(let key)? = rows.first?.first else { throw JournalError.unknownSession }
                accountKey = key
            }
            guard let accountKey else { throw JournalError.unknownSession }
            var inserted = 0
            for (index, event) in events.enumerated() {
                let header = event.header
                guard header.sessionId == sessionId else { throw JournalError.unknownSession }
                let changed = try db.execute(
                    "INSERT OR IGNORE INTO events(event_id, session_id, sequence, json) VALUES(?,?,?,?)",
                    [.text(header.eventId), .text(header.sessionId), .int(Int64(header.sequence)),
                     .text(String(decoding: try event.jsonData(), as: UTF8.self))])
                if changed == 0 { continue }
                inserted += 1
                if failAt == .afterEventInsert(index: index) { throw JournalError.injectedFailure }
                try enqueue(WatchMessage(
                    messageId: makeId(), sentAtUtc: now(), accountKey: accountKey, body: .workoutEvent(event)))
            }
            if inserted == 0 { return }
            if let completed {
                try enqueue(completed, sessionId: sessionId)
                if failAt == .afterCompletedEnqueue { throw JournalError.injectedFailure }
            }
            let state = String(decoding: try JSONEncoder().encode(sessionState), as: UTF8.self)
            try db.execute(
                "INSERT INTO sessions(session_id, account_key, status, state_json) VALUES(?,?,?,?) "
                    + "ON CONFLICT(session_id) DO UPDATE SET status = excluded.status, state_json = excluded.state_json",
                [.text(sessionId), .text(accountKey), .text(sessionState.status), .text(state)])
            if let template {
                try db.execute(
                    "UPDATE sessions SET template_json = ? WHERE session_id = ?", [.text(template), .text(sessionId)])
            }
            // A discarded workout sends nothing: drop whatever was queued for it.
            if sessionState.status == "abandoned" {
                try db.execute("DELETE FROM outbox WHERE session_id = ?", [.text(sessionId)])
            }
            if failAt == .afterSessionUpsert { throw JournalError.injectedFailure }
            if let commandId {
                try insertCommand(sessionId: sessionId, commandId: commandId, result: "applied", reason: nil)
            }
            // A discarded session leaves nothing to resend against; a completed
            // one keeps its rows until the phone's ack, so a resent `finish`
            // stays a duplicate.
            if sessionState.status == "abandoned" {
                try db.execute("DELETE FROM applied_commands WHERE session_id = ?", [.text(sessionId)])
            }
        }
    }

    private func insertCommand(sessionId: String, commandId: String, result: String, reason: String?) throws {
        try db.execute(
            "INSERT OR IGNORE INTO applied_commands(session_id, command_id, result, reason, applied_at_ms) VALUES(?,?,?,?,?)",
            [.text(sessionId), .text(commandId.lowercased()), .text(result),
             reason.map { SQLValue.text($0) } ?? .null,
             .int(Int64((clock().timeIntervalSince1970 * 1000).rounded(.down)))])
    }

    /// Remembers a phone command that changed no event: a rejected one, or one
    /// that had nothing to do. The first result for an id stands.
    public func recordCommand(sessionId: String, commandId: String, result: String, reason: String?) throws {
        try insertCommand(sessionId: sessionId, commandId: commandId, result: result, reason: reason)
    }

    /// What the watch did with a phone command, nil when it never saw the id.
    public func commandResult(sessionId: String, commandId: String) throws -> (result: String, reason: String?)? {
        let rows = try db.query(
            "SELECT result, reason FROM applied_commands WHERE session_id = ? AND command_id = ?",
            [.text(sessionId), .text(commandId.lowercased())])
        guard let row = rows.first, case .text(let result) = row[0] else { return nil }
        if case .text(let reason) = row[1] { return (result, reason) }
        return (result, nil)
    }

    /// Every command the session handled, oldest first.
    public func commandLog(sessionId: String) throws -> [(commandId: String, result: String, reason: String?)] {
        try db.query(
            "SELECT command_id, result, reason FROM applied_commands WHERE session_id = ? ORDER BY rowid",
            [.text(sessionId)]
        ).compactMap { row in
            guard case .text(let id) = row[0], case .text(let result) = row[1] else { return nil }
            if case .text(let reason) = row[2] { return (id, result, reason) }
            return (id, result, nil)
        }
    }

    public func record(
        _ event: WorkoutEventV2, sessionState: ReplayedWorkout, completed: WatchMessage? = nil,
        commandId: String? = nil, template: String? = nil
    ) throws {
        try record(
            [event], sessionState: sessionState, completed: completed, commandId: commandId, template: template)
    }

    public func pendingOutbox(limit: Int) throws -> [WatchMessage] {
        try db.query("SELECT json FROM outbox ORDER BY rowid LIMIT ?", [.int(Int64(limit))]).compactMap { (row: [SQLValue]) -> WatchMessage? in
            guard case .text(let text)? = row.first else { return nil }
            return try decode(text)
        }
    }

    /// Completed workouts waiting for the phone, oldest first. Event messages
    /// in the outbox are not returned.
    public func pendingCompleted(limit: Int) throws -> [WatchMessage] {
        try db.query(
            "SELECT json FROM outbox WHERE type = 'completed_workout' ORDER BY rowid LIMIT ?", [.int(Int64(limit))]
        ).compactMap { (row: [SQLValue]) -> WatchMessage? in
            guard case .text(let text)? = row.first else { return nil }
            return try decode(text)
        }
    }

    /// Queues the finished workout and marks the session `queued` in one
    /// transaction. A second call for the same message changes nothing, and a
    /// session already delivered or rejected stays that way.
    public func queueCompleted(_ message: WatchMessage, sessionId: String) throws {
        try db.transaction {
            try enqueue(message, sessionId: sessionId)
            try db.execute(
                "UPDATE sessions SET delivery = 'queued' WHERE session_id = ? AND delivery IS NULL", [.text(sessionId)])
        }
    }

    // MARK: Standalone activity checkpoint and completion

    private func activityJSON(_ state: ActivitySession) throws -> String {
        String(decoding: try JSONEncoder().encode(state), as: UTF8.self)
    }

    private func activityRows(_ sql: String, _ params: [SQLValue]) throws -> [ActivitySession] {
        try db.query(sql, params).map { row in
            guard case .text(let text)? = row.first else { throw JournalError.unknownSession }
            return try JSONDecoder().decode(ActivitySession.self, from: Data(text.utf8))
        }
    }

    private func requireActivityBinding(_ key: String) throws {
        guard try binding()?.accountKey == key else { throw JournalError.unknownSession }
    }

    public func startActivity(_ state: ActivitySession) throws {
        try db.transaction {
            try requireActivityBinding(state.accountKey)
            guard state.phase == .active, state.revision == 0,
                try activeActivity(accountKey: state.accountKey) == nil,
                try pendingActivityFinishes(accountKey: state.accountKey).isEmpty,
                try activeSession(accountKey: state.accountKey) == nil,
                try follower() == nil
            else { throw SessionError.invalidTransition }
            try db.execute(
                "INSERT INTO activity_sessions(session_id,account_key,phase,revision,state_json) VALUES(?,?,?,?,?)",
                [.text(state.id), .text(state.accountKey), .text(state.phase.rawValue),
                 .int(Int64(state.revision)), .text(try activityJSON(state))])
        }
    }

    /// A checkpoint CAS prevents old UI actions and delayed commands from
    /// overwriting a newer durable state. Binding is checked in the transaction.
    public func updateActivity(_ state: ActivitySession, expectedRevision: Int) throws {
        try db.transaction {
            try requireActivityBinding(state.accountKey)
            guard state.revision == expectedRevision + 1, state.phase != .completed else {
                throw SessionError.invalidTransition
            }
            let changed = try db.execute(
                "UPDATE activity_sessions SET phase=?,revision=?,state_json=? WHERE session_id=? AND account_key=? AND revision=? AND phase IN ('active','paused')",
                [.text(state.phase.rawValue), .int(Int64(state.revision)), .text(try activityJSON(state)),
                 .text(state.id), .text(state.accountKey), .int(Int64(expectedRevision))])
            guard changed == 1 else { throw SessionError.invalidTransition }
        }
    }

    /// Resolve the command and commit its result and state in one transaction.
    /// The first result wins across duplicates, restarts and delivery paths.
    public func applyActivityCommand(
        _ command: SessionCommand, accountKey: String, atMs: Int64
    ) throws -> ActivitySession {
        try db.transaction {
            try requireActivityBinding(accountKey)
            guard var state = try activityRows(
                "SELECT state_json FROM activity_sessions WHERE session_id=? AND account_key=?",
                [.text(command.sessionId.lowercased()), .text(accountKey)]).first
            else { throw JournalError.unknownSession }
            if try commandResult(sessionId: state.id, commandId: command.commandId) != nil {
                return state
            }
            let before = state.revision
            do {
                switch command.command {
                case "pause": try state.pause(atMs: atMs)
                case "resume": try state.resume(atMs: atMs)
                case "finish": try state.finish(atMs: atMs)
                case "discard": try state.discard(atMs: atMs)
                default: throw SessionError.invalidTransition
                }
            } catch SessionError.invalidTransition {
                try insertCommand(sessionId: state.id, commandId: command.commandId,
                                  result: "rejected", reason: "not_allowed")
                return state
            }
            try updateActivity(state, expectedRevision: before)
            try insertCommand(sessionId: state.id, commandId: command.commandId,
                              result: "applied", reason: nil)
            return state
        }
    }

    public func activeActivity(accountKey: String) throws -> ActivitySession? {
        guard try binding()?.accountKey == accountKey else { return nil }
        return try activityRows(
            "SELECT state_json FROM activity_sessions WHERE account_key=? AND phase IN ('active','paused') LIMIT 1",
            [.text(accountKey)]).first
    }

    public func pendingActivityFinishes(accountKey: String) throws -> [ActivitySession] {
        guard try binding()?.accountKey == accountKey else { return [] }
        return try activityRows(
            "SELECT state_json FROM activity_sessions WHERE account_key=? AND phase='finishing' ORDER BY rowid",
            [.text(accountKey)])
    }

    public func completedActivities(accountKey: String) throws -> [ActivitySession] {
        guard try binding()?.accountKey == accountKey else { return [] }
        return try activityRows(
            "SELECT state_json FROM activity_sessions WHERE account_key=? AND phase='completed' ORDER BY rowid DESC",
            [.text(accountKey)])
    }

    /// Completion and its existing outbox row commit together. Replaying the
    /// same finish returns the same message, even after the phone acknowledged it.
    public func completeActivity(_ state: ActivitySession, healthkitWorkoutUuid: String?) throws -> WatchMessage {
        try db.transaction {
            try requireActivityBinding(state.accountKey)
            guard let current = try activityRows(
                "SELECT state_json FROM activity_sessions WHERE session_id=? AND account_key=?",
                [.text(state.id), .text(state.accountKey)]).first else { throw JournalError.unknownSession }
            if current.phase == .completed { return try current.completionMessage() }
            guard current == state, current.phase == .finishing else { throw SessionError.invalidTransition }
            var completed = current
            try completed.complete(healthkitWorkoutUuid: healthkitWorkoutUuid)
            let message = try completed.completionMessage()
            try enqueue(message, sessionId: state.id)
            if failAt == .afterCompletedEnqueue { throw JournalError.injectedFailure }
            let changed = try db.execute(
                "UPDATE activity_sessions SET phase='completed',revision=?,state_json=?,delivery='queued' WHERE session_id=? AND account_key=? AND revision=?",
                [.int(Int64(completed.revision)), .text(try activityJSON(completed)), .text(state.id),
                 .text(state.accountKey), .int(Int64(state.revision))])
            guard changed == 1 else { throw SessionError.invalidTransition }
            return message
        }
    }

    // MARK: Following a workout the phone owns

    /// Remembers the workout this watch follows (one at a time).
    public func saveFollower(sessionId: String, accountKey: String, joinedAtMs: Int64, phase: String) throws {
        try db.execute(
            "INSERT OR REPLACE INTO follower(slot, session_id, account_key, joined_at_ms, phase) VALUES(1,?,?,?,?)",
            [.text(sessionId.lowercased()), .text(accountKey), .int(joinedAtMs), .text(phase)])
    }

    public func follower() throws -> FollowerRow? {
        let rows = try db.query("SELECT session_id, account_key, joined_at_ms, phase FROM follower WHERE slot = 1")
        guard let row = rows.first, case .text(let session) = row[0], case .text(let key) = row[1],
            case .int(let joined) = row[2], case .text(let phase) = row[3]
        else { return nil }
        return FollowerRow(sessionId: session, accountKey: key, joinedAtMs: joined, phase: phase)
    }

    public func clearFollower() throws {
        try db.execute("DELETE FROM follower")
    }

    /// Queues the `workout_link` for the phone's workout and drops the follower
    /// row in one transaction. False (nothing written) when a link for that
    /// workout was already queued, or already acked.
    @discardableResult
    public func queueWorkoutLink(_ message: WatchMessage) throws -> Bool {
        guard case .workoutLink(let workoutId, _) = message.body else { return false }
        return try db.transaction { () throws -> Bool in
            let inserted = try db.execute(
                "INSERT OR IGNORE INTO links(workout_id, account_key, message_id) VALUES(?,?,?)",
                [.text(workoutId.lowercased()), .text(message.accountKey), .text(message.messageId.lowercased())])
            guard inserted > 0 else { return false }
            try enqueue(message, sessionId: workoutId.lowercased())
            try db.execute("DELETE FROM follower")
            return true
        }
    }

    /// Links waiting for the phone's ack, oldest first.
    public func pendingLinks(limit: Int) throws -> [WatchMessage] {
        try db.query(
            "SELECT json FROM outbox WHERE type = 'workout_link' ORDER BY rowid LIMIT ?", [.int(Int64(limit))]
        ).compactMap { (row: [SQLValue]) -> WatchMessage? in
            guard case .text(let text)? = row.first else { return nil }
            return try decode(text)
        }
    }

    /// The account key of a queued link, nil when it is not queued.
    public func queuedLinkAccountKey(messageId: String) throws -> String? {
        let rows = try db.query(
            "SELECT account_key FROM outbox WHERE message_id = ? AND type = 'workout_link'",
            [.text(messageId.lowercased())])
        guard case .text(let key)? = rows.first?.first else { return nil }
        return key
    }

    /// Applies the phone's `ack` for a completed workout: the message, the
    /// session's other queued messages, its events and applied commands are
    /// deleted and the session is marked `delivered` (`stored`, `duplicate`) or
    /// `rejected`. An unknown or already applied id returns nil.
    public func applyAck(ackedMessageId: String, result: String) throws -> AckEffect? {
        try db.transaction { () throws -> AckEffect? in
            let linkRows = try db.query(
                "SELECT session_id FROM outbox WHERE message_id = ? AND type = 'workout_link'",
                [.text(ackedMessageId.lowercased())])
            if case .text(let workoutId)? = linkRows.first?.first {
                // Stored, duplicate or refused: the link is settled either way.
                try db.execute("DELETE FROM outbox WHERE message_id = ?", [.text(ackedMessageId.lowercased())])
                try db.execute("UPDATE links SET acked = 1 WHERE workout_id = ?", [.text(workoutId)])
                return AckEffect.linked(workoutId: workoutId)
            }
            let rows = try db.query(
                "SELECT session_id FROM outbox WHERE message_id = ? AND type = 'completed_workout'",
                [.text(ackedMessageId.lowercased())])
            guard case .text(let sessionId)? = rows.first?.first else { return nil }
            if sessionId.isEmpty {
                try db.execute("DELETE FROM outbox WHERE message_id = ?", [.text(ackedMessageId.lowercased())])
                return nil
            }
            let rejected = result == "rejected"
            try db.execute("DELETE FROM outbox WHERE session_id = ?", [.text(sessionId)])
            try db.execute("DELETE FROM events WHERE session_id = ?", [.text(sessionId)])
            try db.execute("DELETE FROM applied_commands WHERE session_id = ?", [.text(sessionId)])
            try db.execute(
                "UPDATE sessions SET delivery = ? WHERE session_id = ?",
                [.text(rejected ? "rejected" : "delivered"), .text(sessionId)])
            try db.execute(
                "UPDATE activity_sessions SET delivery = ? WHERE session_id = ?",
                [.text(rejected ? "rejected" : "delivered"), .text(sessionId)])
            if rejected { return AckEffect.rejected(sessionId: sessionId) }
            return AckEffect.delivered(sessionId: sessionId)
        }
    }

    /// `queued`, `delivered` or `rejected`; nil before the workout is queued.
    public func delivery(sessionId: String) throws -> String? {
        let rows = try db.query("SELECT delivery FROM sessions WHERE session_id = ?", [.text(sessionId)])
        guard case .text(let text)? = rows.first?.first else { return nil }
        return text
    }

    /// Every stored event of a session in sequence order, whatever its status.
    public func events(sessionId: String) throws -> [WorkoutEventV2] {
        try db.query("SELECT json FROM events WHERE session_id = ? ORDER BY sequence", [.text(sessionId)])
            .compactMap { row -> WorkoutEventV2? in
                guard case .text(let text) = row[0] else { return nil }
                return try? WorkoutEventV2(json: Data(text.utf8))
            }
    }

    /// The account key of a queued completed workout, nil when it is not queued.
    public func queuedCompletedAccountKey(messageId: String) throws -> String? {
        let rows = try db.query(
            "SELECT account_key FROM outbox WHERE message_id = ? AND type = 'completed_workout'",
            [.text(messageId.lowercased())])
        guard case .text(let key)? = rows.first?.first else { return nil }
        return key
    }

    /// Sessions of `accountKey` that were completed but whose workout was never
    /// queued (the app stopped between the two steps of finishing).
    public func sessionsAwaitingQueue(accountKey: String) throws -> [String] {
        try db.query(
            "SELECT session_id FROM sessions WHERE account_key = ? AND status = 'completed' AND delivery IS NULL "
                + "ORDER BY rowid", [.text(accountKey)]
        ).compactMap { row in
            guard case .text(let id)? = row.first else { return nil }
            return id
        }
    }

    /// The same, for every account: `(sessionId, accountKey)` pairs. Queueing
    /// needs no binding; only sending does.
    public func allSessionsAwaitingQueue() throws -> [(sessionId: String, accountKey: String)] {
        try db.query(
            "SELECT session_id, account_key FROM sessions WHERE status = 'completed' AND delivery IS NULL "
                + "ORDER BY rowid"
        ).compactMap { row in
            guard case .text(let id)? = row.first, case .text(let key)? = row.last else { return nil }
            return (id, key)
        }
    }

    /// Queued completed workouts, split by whether they belong to `boundKey`.
    public func waitingCounts(boundKey: String?) throws -> (thisAccount: Int, otherAccounts: Int) {
        var mine = 0
        var other = 0
        for row in try db.query("SELECT account_key FROM outbox WHERE type = 'completed_workout'") {
            guard case .text(let key)? = row.first else { continue }
            if let boundKey, key == boundKey { mine += 1 } else { other += 1 }
        }
        return (mine, other)
    }

    /// Saves the template. With `commandId` the phone command that asked for
    /// it is recorded in the same transaction.
    public func saveTemplate(sessionId: String, json: String, commandId: String? = nil) throws {
        try db.transaction {
            try db.execute(
                "UPDATE sessions SET template_json = ? WHERE session_id = ?", [.text(json), .text(sessionId)])
            if let commandId {
                try insertCommand(sessionId: sessionId, commandId: commandId, result: "applied", reason: nil)
            }
        }
    }

    public func template(sessionId: String) throws -> String? {
        let rows = try db.query("SELECT template_json FROM sessions WHERE session_id = ?", [.text(sessionId)])
        guard case .text(let text)? = rows.first?.first else { return nil }
        return text
    }

    /// Removes the acknowledged message; acknowledging twice does nothing.
    public func acknowledge(messageId: UUID) throws {
        try db.execute("DELETE FROM outbox WHERE message_id = ?", [.text(messageId.uuidString.lowercased())])
    }

    /// Queues a completed workout for the phone.
    public func saveCompleted(_ message: WatchMessage) throws {
        try db.transaction { try enqueue(message) }
    }

    /// Remembers which account the phone is signed in as (one row). The
    /// caller clears the previous account first when the key changes.
    public func saveBinding(_ message: WatchMessage) throws {
        guard case .accountBinding(let unit) = message.body,
            let sentAtMs = WatchTimestamp.milliseconds(message.sentAtUtc)
        else { throw ContractError("invalid_value") }
        try db.execute(
            "INSERT OR REPLACE INTO binding(slot, account_key, unit, message_id, sent_at_ms) VALUES(1,?,?,?,?)",
            [.text(message.accountKey), .text(unit), .text(message.messageId.lowercased()), .int(sentAtMs)])
    }

    /// The stored binding with the id and send time of the message it came
    /// from (0 for a row written before version 4).
    public func bindingState() throws -> (accountKey: String, messageId: String, sentAtMs: Int64)? {
        let rows = try db.query("SELECT account_key, message_id, sent_at_ms FROM binding WHERE slot = 1")
        guard let row = rows.first, case .text(let key) = row[0], case .text(let id) = row[1],
            case .int(let ms) = row[2]
        else { return nil }
        return (key, id, ms)
    }

    /// When the phone last told the watch `key` was cleared, if ever. A
    /// binding sent before that is stale and must not be applied.
    public func clearedAt(_ key: String) throws -> Int64? {
        let rows = try db.query("SELECT sent_at_ms FROM cleared WHERE account_key = ?", [.text(key)])
        guard case .int(let ms)? = rows.first?.first else { return nil }
        return ms
    }

    /// Remembers a clear, keeping the newest time seen for the key.
    public func recordCleared(_ key: String, sentAtMs: Int64) throws {
        try db.execute(
            "INSERT INTO cleared(account_key, sent_at_ms) VALUES(?,?) "
                + "ON CONFLICT(account_key) DO UPDATE SET sent_at_ms = MAX(sent_at_ms, excluded.sent_at_ms)",
            [.text(key), .int(sentAtMs)])
    }

    /// Remembers when the watch last stored phone data. Only the time is
    /// kept; it drives the "Synced 10:43" line and holds no health values.
    public func recordReceived(atMs: Int64) throws {
        try db.execute(
            "INSERT OR REPLACE INTO link_state(slot, last_received_ms) VALUES(1,?)", [.int(atMs)])
    }

    public func lastReceivedMs() throws -> Int64? {
        let rows = try db.query("SELECT last_received_ms FROM link_state WHERE slot = 1")
        guard case .int(let ms)? = rows.first?.first else { return nil }
        return ms
    }

    /// Deletes every health snapshot that is not for `localDate`.
    public func purgeHealth(exceptLocalDate localDate: String) throws {
        try db.execute("DELETE FROM health WHERE local_date != ?", [.text(localDate)])
    }

    public func binding() throws -> (accountKey: String, unit: String)? {
        let rows = try db.query("SELECT account_key, unit FROM binding WHERE slot = 1")
        guard let row = rows.first, case .text(let key) = row[0], case .text(let unit) = row[1] else { return nil }
        return (key, unit)
    }

    public func savePlans(_ message: WatchMessage) throws {
        guard case .plansSnapshot = message.body else { throw ContractError("invalid_value") }
        try db.execute(
            "INSERT OR REPLACE INTO plans(account_key, json) VALUES(?,?)",
            [.text(message.accountKey), .text(try encode(message))])
    }

    public func plans(accountKey: String) throws -> WatchMessage? {
        let rows = try db.query("SELECT json FROM plans WHERE account_key = ?", [.text(accountKey)])
        guard case .text(let text)? = rows.first?.first else { return nil }
        return try decode(text)
    }

    public func saveHealth(_ message: WatchMessage) throws {
        guard case .healthSnapshot(let localDate, _) = message.body else { throw ContractError("invalid_value") }
        try db.transaction {
            try db.execute("DELETE FROM health WHERE local_date != ?", [.text(localDate)])
            try db.execute(
                "INSERT OR REPLACE INTO health(account_key, local_date, json) VALUES(?,?,?)",
                [.text(message.accountKey), .text(localDate), .text(try encode(message))])
        }
    }

    /// Today's snapshot only. Health values are cleared at local midnight
    /// (ADR-0012), so rows for any other date are deleted here, on read and on
    /// save, and are never returned.
    public func health(accountKey: String, forLocalDate localDate: String) throws -> WatchMessage? {
        try purgeHealth(exceptLocalDate: localDate)
        let rows = try db.query(
            "SELECT json FROM health WHERE account_key = ? AND local_date = ?",
            [.text(accountKey), .text(localDate)])
        guard case .text(let text)? = rows.first?.first else { return nil }
        return try decode(text)
    }

    /// Drops the plans, health snapshot and binding for `key`. With `wipeUnsent` (account
    /// deletion only) it also drops that key's sessions, events and queue.
    public func clearAccount(_ key: String, wipeUnsent: Bool) throws {
        try db.transaction {
            try db.execute("DELETE FROM plans WHERE account_key = ?", [.text(key)])
            try db.execute("DELETE FROM health WHERE account_key = ?", [.text(key)])
            // The received time belongs to the bound account, so it goes with it.
            try db.execute(
                "DELETE FROM link_state WHERE EXISTS (SELECT 1 FROM binding WHERE account_key = ?)", [.text(key)])
            try db.execute("DELETE FROM binding WHERE account_key = ?", [.text(key)])
            try db.execute(
                "INSERT INTO route_account_cleanup(account_key,wipe) VALUES(?,?) "
                    + "ON CONFLICT(account_key) DO UPDATE SET wipe=MAX(wipe,excluded.wipe)",
                [.text(key), .int(wipeUnsent ? 1 : 0)])
            guard wipeUnsent else { return }
            try db.execute(
                "DELETE FROM applied_commands WHERE session_id IN (SELECT session_id FROM activity_sessions WHERE account_key = ?)",
                [.text(key)])
            try db.execute("DELETE FROM activity_sessions WHERE account_key = ?", [.text(key)])
            try db.execute(
                "DELETE FROM events WHERE session_id IN (SELECT session_id FROM sessions WHERE account_key = ?)",
                [.text(key)])
            try db.execute(
                "DELETE FROM applied_commands WHERE session_id IN (SELECT session_id FROM sessions WHERE account_key = ?)",
                [.text(key)])
            try db.execute("DELETE FROM sessions WHERE account_key = ?", [.text(key)])
            try db.execute("DELETE FROM follower WHERE account_key = ?", [.text(key)])
            try db.execute("DELETE FROM links WHERE account_key = ?", [.text(key)])
            try db.execute("DELETE FROM outbox WHERE account_key = ?", [.text(key)])
        }
    }

    /// Cleanup is a durable intent, so a crash between clearing the binding
    /// and purging the separate route database cannot make a purge disappear.
    public func routeAccountCleanups() throws -> [(accountKey: String, wipe: Bool)] {
        try db.query("SELECT account_key,wipe FROM route_account_cleanup ORDER BY account_key").map { row in
            guard case .text(let key) = row[0], case .int(let wipe) = row[1]
            else { throw JournalError.unknownSession }
            return (key, wipe != 0)
        }
    }

    public func finishRouteAccountCleanup(accountKey: String, wipe: Bool) throws {
        try db.execute("DELETE FROM route_account_cleanup WHERE account_key=? AND wipe=?",
                       [.text(accountKey), .int(wipe ? 1 : 0)])
    }

    /// Drops a binding the phone has not refreshed for `maxSilenceDays`, and
    /// keeps only the newest `maxTombstones` clear tombstones. Returns true
    /// when the binding was dropped. Nothing is dropped while a workout is
    /// active or paused, and unsent workouts are never dropped. The binding's
    /// send time becomes the account's tombstone, so a replay of the old
    /// application context is ignored and is never removed by the cap of
    /// the same call. Tombstones are capped by count, never by age, because the watch replays the last application context on launch.
    @discardableResult
    public func pruneStale(nowMs: Int64, maxSilenceDays: Int = 90, maxTombstones: Int = 20) throws -> Bool {
        try db.transaction { () throws -> Bool in
            var dropped = false
            var droppedKey = ""
            if let binding = try bindingState(), let received = try lastReceivedMs(),
                received < nowMs - Int64(maxSilenceDays) * 86_400_000
            {
                let busy = try db.query(
                    "SELECT 1 FROM sessions WHERE account_key = ? AND status IN ('active','paused') "
                        + "UNION SELECT 1 FROM follower WHERE account_key = ? "
                        + "UNION SELECT 1 FROM activity_sessions WHERE account_key = ? AND phase IN ('active','paused','finishing') LIMIT 1",
                    [.text(binding.accountKey), .text(binding.accountKey), .text(binding.accountKey)])
                if busy.isEmpty {
                    try recordCleared(binding.accountKey, sentAtMs: binding.sentAtMs)
                    try clearAccount(binding.accountKey, wipeUnsent: false)
                    dropped = true
                    droppedKey = binding.accountKey
                }
            }
            // The tombstone just written may be older than the others (it
            // carries the binding's send time), so it is kept and the newest
            // others fill the rest of the cap.
            try db.execute(
                "DELETE FROM cleared WHERE account_key != ? AND account_key NOT IN "
                    + "(SELECT account_key FROM cleared WHERE account_key != ? "
                    + "ORDER BY sent_at_ms DESC, account_key LIMIT ?)",
                [.text(droppedKey), .text(droppedKey), .int(Int64(dropped ? maxTombstones - 1 : maxTombstones))])
            return dropped
        }
    }

    /// `accountKey`'s newest active or paused session with its events, replayed
    /// state and the phone command ids already applied. Another account's
    /// session is never returned.
    public func activeSession(
        accountKey: String
    ) throws -> (sessionId: String, events: [WorkoutEventV2], state: ReplayedWorkout, commandIds: Set<String>)? {
        let rows = try db.query(
            "SELECT session_id FROM sessions WHERE account_key = ? AND status IN ('active','paused') "
                + "ORDER BY rowid DESC LIMIT 1", [.text(accountKey)])
        guard case .text(let sessionId)? = rows.first?.first else { return nil }
        let events = try db.query(
            "SELECT json FROM events WHERE session_id = ? ORDER BY sequence", [.text(sessionId)]
        ).compactMap { row -> WorkoutEventV2? in
            guard case .text(let text) = row[0] else { return nil }
            return try? WorkoutEventV2(json: Data(text.utf8))
        }
        let commands = try db.query(
            "SELECT command_id FROM applied_commands WHERE session_id = ?", [.text(sessionId)]
        ).compactMap { row -> String? in
            guard case .text(let text) = row[0] else { return nil }
            return text
        }
        return (sessionId, events, replay(events), Set(commands))
    }
}

/// Wire codec only: the caller must validate the paired peer, account,
/// workout identity and deletion tombstone before accepting an archive.
public enum ActivityRoutePacket {
    public struct Point: Equatable {
        public let latitudeE7: Int32
        public let longitudeE7: Int32
        public let elapsedDeciseconds: Int32
        public let accuracyDm: Int32

        public init(latitudeE7: Int32, longitudeE7: Int32, elapsedDeciseconds: Int32, accuracyDm: Int32) {
            self.latitudeE7 = latitudeE7
            self.longitudeE7 = longitudeE7
            self.elapsedDeciseconds = elapsedDeciseconds
            self.accuracyDm = accuracyDm
        }
    }

    public static let maxBytes = 4 * 1024 * 1024
    public static let maxPoints = 200_000
    public static let maxSegments = 4096
    public static let maxElapsedDeciseconds: Int32 = 99_999_990

    public enum Invalid: Error { case packet }

    private static func append(_ value: Int32, to bytes: inout Data) {
        var word = value.bigEndian
        Swift.withUnsafeBytes(of: &word) { bytes.append(contentsOf: $0) }
    }

    private static func validate(_ point: Point, after previous: Int32, until limit: Int32) throws {
        guard (-900_000_000...900_000_000).contains(point.latitudeE7),
              (-1_800_000_000...1_800_000_000).contains(point.longitudeE7),
              point.elapsedDeciseconds >= 0, point.elapsedDeciseconds >= previous,
              point.elapsedDeciseconds <= limit, (0...250).contains(point.accuracyDm)
        else { throw Invalid.packet }
    }

    public static func digest(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func encode(_ segments: [[Point]]) throws -> Data {
        guard !segments.isEmpty, segments.count <= maxSegments else { throw Invalid.packet }
        var count = 0
        for segment in segments {
            guard !segment.isEmpty, segment.count <= maxPoints - count else { throw Invalid.packet }
            count += segment.count
        }
        guard 16 + segments.count * 4 + count * 16 <= maxBytes else { throw Invalid.packet }
        var data = Data([0x42, 0x52, 0x41, 0x52])
        append(1, to: &data)
        append(Int32(segments.count), to: &data)
        append(Int32(count), to: &data)
        var previous: Int32 = -1
        for segment in segments {
            append(Int32(segment.count), to: &data)
            for point in segment {
                try validate(point, after: previous, until: maxElapsedDeciseconds)
                previous = point.elapsedDeciseconds
                append(point.latitudeE7, to: &data)
                append(point.longitudeE7, to: &data)
                append(point.elapsedDeciseconds, to: &data)
                append(point.accuracyDm, to: &data)
            }
        }
        return data
    }

    public static func decode(_ data: Data, sha256: String, maxElapsedDeciseconds limit: Int32) throws -> [[Point]] {
        guard data.count >= 36, data.count <= maxBytes, limit >= 0,
              limit <= maxElapsedDeciseconds, sha256.count == 64, digest(data) == sha256,
              data.prefix(4) == Data([0x42, 0x52, 0x41, 0x52])
        else { throw Invalid.packet }
        let bytes = [UInt8](data)
        var offset = 4
        func read() throws -> Int32 {
            guard offset <= bytes.count - 4 else { throw Invalid.packet }
            let raw = (UInt32(bytes[offset]) << 24) | (UInt32(bytes[offset + 1]) << 16)
                | (UInt32(bytes[offset + 2]) << 8) | UInt32(bytes[offset + 3])
            offset += 4
            return Int32(bitPattern: raw)
        }
        guard try read() == 1 else { throw Invalid.packet }
        let segments = Int(try read())
        let total = Int(try read())
        guard (1...maxSegments).contains(segments), (1...maxPoints).contains(total),
              segments <= total, 16 + segments * 4 + total * 16 == bytes.count
        else { throw Invalid.packet }
        var left = total
        var previous: Int32 = -1
        var result: [[Point]] = []
        for _ in 0..<segments {
            let count = Int(try read())
            guard count > 0, count <= left else { throw Invalid.packet }
            var points: [Point] = []
            points.reserveCapacity(count)
            for _ in 0..<count {
                let point = Point(latitudeE7: try read(), longitudeE7: try read(),
                                  elapsedDeciseconds: try read(), accuracyDm: try read())
                try validate(point, after: previous, until: limit)
                previous = point.elapsedDeciseconds
                points.append(point)
            }
            left -= count
            result.append(points)
        }
        guard left == 0, offset == bytes.count else { throw Invalid.packet }
        return result
    }
}


/// A separate, account-scoped local route database. On watchOS the caller
/// must create/open it in protected, backup-excluded storage before any
/// coordinates can be written. It is never a workout outbox.
public final class WatchRouteArchive {
    public struct Entry: Equatable, Identifiable {
        public let id: String
        public let startedAtMs: Int64
        public let completedAtMs: Int64
        public let kind: String
        public let pointCount: Int
        public let delivered: Bool
    }

    public enum ArchiveError: Error { case invalid, wrongAccount, missing, full, conflict }

    private let db: SQLiteDatabase
    private let boundAccount: () throws -> String?
    private let maxArchivePoints: Int
    // A conservative provisional cap; never evict the only copy to make
    // room. The owner measures a production budget at the device gate.
    public init(url: URL, maxArchivePoints: Int = 1_000_000,
                boundAccount: @escaping () throws -> String?) throws {
        guard maxArchivePoints > 0 else { throw ArchiveError.invalid }
        self.boundAccount = boundAccount
        self.maxArchivePoints = maxArchivePoints
        db = try SQLiteDatabase(url: url, useWAL: false)
        try db.execute("PRAGMA secure_delete=ON")
        try db.transaction {
            try db.execute("CREATE TABLE IF NOT EXISTS routes(account_key TEXT NOT NULL,workout_id TEXT NOT NULL,start_ms INTEGER NOT NULL,end_ms INTEGER,kind TEXT NOT NULL,delivered INTEGER NOT NULL DEFAULT 0,PRIMARY KEY(account_key,workout_id))")
            try db.execute("CREATE TABLE IF NOT EXISTS route_points(account_key TEXT NOT NULL,workout_id TEXT NOT NULL,seq INTEGER NOT NULL,segment INTEGER NOT NULL,lat INTEGER NOT NULL,lon INTEGER NOT NULL,elapsed INTEGER NOT NULL,accuracy INTEGER NOT NULL,PRIMARY KEY(account_key,workout_id,seq))")
            try db.execute("CREATE TABLE IF NOT EXISTS route_tombstones(account_key TEXT NOT NULL,workout_id TEXT NOT NULL,PRIMARY KEY(account_key,workout_id))")
            try db.execute("CREATE TABLE IF NOT EXISTS background_route_grants(account_key TEXT PRIMARY KEY,epoch TEXT NOT NULL,enabled INTEGER NOT NULL,sent_ms INTEGER NOT NULL)")
            try db.execute("CREATE TABLE IF NOT EXISTS background_route_attempts(account_key TEXT NOT NULL,workout_id TEXT NOT NULL,epoch TEXT NOT NULL,attempt_ms INTEGER NOT NULL,PRIMARY KEY(account_key,workout_id,epoch))")
        }
    }

    // The grant is delivered by the OS-paired phone, independently of the
    // live reconciliation epoch. A delayed grant cannot undo revocation.
    public func saveBackgroundGrant(_ wire: RouteWire) throws -> Bool {
        try check(wire.accountKey,wire.workoutId)
        guard wire.type == "hello", let enabled = wire.enabled, let sent = wire.sentAtMs
        else { throw ArchiveError.invalid }
        return try db.transaction {
            let old = try db.query("SELECT sent_ms FROM background_route_grants WHERE account_key=?", [.text(wire.accountKey)]).first
            if let old, try int(old[0]) >= sent { return false }
            try db.execute("INSERT INTO background_route_grants(account_key,epoch,enabled,sent_ms) VALUES(?,?,?,?) ON CONFLICT(account_key) DO UPDATE SET epoch=excluded.epoch,enabled=excluded.enabled,sent_ms=excluded.sent_ms",
                [.text(wire.accountKey),.text(wire.epoch),.int(enabled ? 1 : 0),.int(sent)])
            try db.execute("DELETE FROM background_route_attempts WHERE account_key=? AND epoch<>?", [.text(wire.accountKey),.text(wire.epoch)])
            return true
        }
    }

    public func backgroundGrant(accountKey key: String) throws -> RouteWire? {
        guard try boundAccount() == key else { throw ArchiveError.wrongAccount }
        guard let row = try db.query("SELECT epoch,enabled,sent_ms FROM background_route_grants WHERE account_key=?", [.text(key)]).first,
              case .text(let epoch) = row[0] else { return nil }
        let reserved = "00000000-0000-4000-8000-000000000000"
        let raw: [String:Any] = ["v":1,"type":"hello","account_key":key,"epoch":epoch,
            "transfer_id":reserved,"workout_id":reserved,"enabled":try int(row[1]) != 0,"sent_at_ms":try int(row[2])]
        return try RouteWire(json:String(decoding:JSONSerialization.data(withJSONObject:raw),as:UTF8.self))
    }

    public func backgroundRetryAllowed(accountKey key: String, workoutId id: String, epoch: String, nowMs: Int64) throws -> Bool {
        try check(key,id)
        guard let grant = try backgroundGrant(accountKey:key), grant.enabled == true, grant.epoch == epoch else { return false }
        let row = try db.query("SELECT attempt_ms FROM background_route_attempts WHERE account_key=? AND workout_id=? AND epoch=?",args(key,id)+[.text(epoch)]).first
        guard let row else { return true }
        return nowMs - (try int(row[0])) >= 300_000
    }

    public func markBackgroundAttempt(accountKey key: String, workoutId id: String, epoch: String, nowMs: Int64) throws {
        try check(key,id)
        try db.execute("INSERT INTO background_route_attempts(account_key,workout_id,epoch,attempt_ms) VALUES(?,?,?,?) ON CONFLICT(account_key,workout_id,epoch) DO UPDATE SET attempt_ms=excluded.attempt_ms",
            args(key,id)+[.text(epoch),.int(nowMs)])
    }

    private func check(_ key: String, _ id: String) throws {
        guard key.count == 64, key.allSatisfy({ "0123456789abcdef".contains($0) }),
              UUID(uuidString: id) != nil, id == id.lowercased()
        else { throw ArchiveError.invalid }
        guard try boundAccount() == key else { throw ArchiveError.wrongAccount }
    }

    private func args(_ key: String, _ id: String) -> [SQLValue] { [.text(key), .text(id)] }

    private func int(_ value: SQLValue) throws -> Int64 {
        guard case .int(let number) = value else { throw ArchiveError.invalid }
        return number
    }

    private func tombstoned(_ key: String, _ id: String) throws -> Bool {
        try !db.query("SELECT 1 FROM route_tombstones WHERE account_key=? AND workout_id=?", args(key, id)).isEmpty
    }

    public func begin(accountKey key: String, workoutId id: String, kind: String, startedAtMs: Int64) throws {
        try check(key, id)
        guard ["walk","run","cycle","hike"].contains(kind), startedAtMs >= 0 else { throw ArchiveError.invalid }
        try db.transaction {
            guard try !tombstoned(key, id) else { throw ArchiveError.conflict }
            let existing = try db.query("SELECT start_ms,kind,end_ms FROM routes WHERE account_key=? AND workout_id=?", args(key,id))
            if let row = existing.first {
                guard row == [.int(startedAtMs), .text(kind), .null] else { throw ArchiveError.conflict }
                return
            }
            try db.execute("INSERT INTO routes(account_key,workout_id,start_ms,kind) VALUES(?,?,?,?)",
                           args(key,id) + [.int(startedAtMs),.text(kind)])
        }
    }

    /// Appends at most a bounded batch. Sequence and segment are durable;
    /// restarting the recorder starts a new segment rather than joining a gap.
    public func append(accountKey key: String, workoutId id: String,
                       points: [ActivityRoutePacket.Point], startsSegment: Bool) throws {
        try check(key,id)
        guard !points.isEmpty, points.count <= 256 else { throw ArchiveError.invalid }
        _ = try ActivityRoutePacket.encode([points])
        try db.transaction {
            guard try !tombstoned(key,id),
                  let row = try db.query("SELECT end_ms FROM routes WHERE account_key=? AND workout_id=?", args(key,id)).first,
                  row[0] == .null else { throw ArchiveError.missing }
            let tail = try db.query("SELECT seq,segment,elapsed FROM route_points WHERE account_key=? AND workout_id=? ORDER BY seq DESC LIMIT 1",args(key,id)).first
            var seq = try tail.map { try int($0[0]) + 1 } ?? 0
            let segment = try tail.map { try int($0[1]) + (startsSegment ? 1 : 0) } ?? 0
            let lastTime = try tail.map { try int($0[2]) } ?? -1
            let total = try int(db.query("SELECT count(*) FROM route_points")[0][0])
            guard seq + Int64(points.count) <= Int64(ActivityRoutePacket.maxPoints),
                  segment < Int64(ActivityRoutePacket.maxSegments),
                  total + Int64(points.count) <= Int64(maxArchivePoints)
            else { throw ArchiveError.full }
            guard Int64(points[0].elapsedDeciseconds) > lastTime else { throw ArchiveError.invalid }
            for p in points {
                try db.execute("INSERT INTO route_points(account_key,workout_id,seq,segment,lat,lon,elapsed,accuracy) VALUES(?,?,?,?,?,?,?,?)",
                    args(key,id) + [.int(seq),.int(segment),.int(Int64(p.latitudeE7)),.int(Int64(p.longitudeE7)),
                                    .int(Int64(p.elapsedDeciseconds)),.int(Int64(p.accuracyDm))])
                seq += 1
            }
        }
    }

    public func finish(accountKey key: String, workoutId id: String, completedAtMs: Int64) throws {
        try check(key,id)
        try db.transaction {
            guard try !tombstoned(key,id),
                  let row = try db.query("SELECT start_ms,end_ms FROM routes WHERE account_key=? AND workout_id=?",args(key,id)).first
            else { throw ArchiveError.missing }
            let start = try int(row[0])
            guard completedAtMs >= start,
                  (completedAtMs-start)/100 <= Int64(ActivityRoutePacket.maxElapsedDeciseconds)
            else { throw ArchiveError.invalid }
            if row[1] != .null {
                guard row[1] == .int(completedAtMs) else { throw ArchiveError.conflict }
                return
            }
            // Location callbacks may have a later timestamp than the user's
            // finish tap; do not publish those points.
            try db.execute("DELETE FROM route_points WHERE account_key=? AND workout_id=? AND elapsed>?",
                           args(key,id) + [.int((completedAtMs-start)/100)])
            try db.execute("UPDATE routes SET end_ms=? WHERE account_key=? AND workout_id=?",
                           [.int(completedAtMs)] + args(key,id))
        }
    }

    public func entries(accountKey key: String) throws -> [Entry] {
        guard try boundAccount() == key else { throw ArchiveError.wrongAccount }
        return try db.query(
            "SELECT r.workout_id,r.start_ms,r.end_ms,r.kind,count(p.seq),r.delivered FROM routes r JOIN route_points p ON r.account_key=p.account_key AND r.workout_id=p.workout_id WHERE r.account_key=? AND r.end_ms IS NOT NULL GROUP BY r.workout_id ORDER BY r.end_ms DESC",
            [.text(key)]).map { row in
                guard case .text(let id) = row[0], case .text(let kind) = row[3]
                else { throw ArchiveError.invalid }
                return Entry(id:id, startedAtMs:try int(row[1]), completedAtMs:try int(row[2]),
                    kind:kind, pointCount:Int(try int(row[4])), delivered:try int(row[5]) != 0)
            }
    }

    public func segments(accountKey key: String, workoutId id: String) throws -> [[ActivityRoutePacket.Point]] {
        try check(key,id)
        guard try !tombstoned(key,id),
              let row = try db.query("SELECT end_ms FROM routes WHERE account_key=? AND workout_id=?",args(key,id)).first,
              row[0] != .null else { throw ArchiveError.missing }
        var segments: [[ActivityRoutePacket.Point]] = []
        var last: Int64 = -1
        for row in try db.query("SELECT segment,lat,lon,elapsed,accuracy FROM route_points WHERE account_key=? AND workout_id=? ORDER BY seq",args(key,id)) {
            let seg = try int(row[0])
            if seg != last { segments.append([]); last = seg }
            guard let lat = Int32(exactly: try int(row[1])), let lon = Int32(exactly: try int(row[2])),
                  let at = Int32(exactly: try int(row[3])), let accuracy = Int32(exactly: try int(row[4]))
            else { throw ArchiveError.invalid }
            segments[segments.count-1].append(.init(latitudeE7:lat,longitudeE7:lon,elapsedDeciseconds:at,accuracyDm:accuracy))
        }
        return segments
    }

    /// Called only with a live, current phone manifest that names a known
    /// completed outdoor workout. Import and receiver delivery marker commit
    /// together; replay never replaces a different route or tombstone.
    public func importReplica(_ manifest: RouteWire, packet: Data) throws {
        let key = manifest.accountKey, id = manifest.workoutId
        try check(key,id)
        guard manifest.type == "file", let start = manifest.start, let end = manifest.end,
              let kind = manifest.kind, let hash = manifest.digest, manifest.size == packet.count,
              let limit = Int32(exactly:(end-start)/100)
        else { throw ArchiveError.invalid }
        let points = try ActivityRoutePacket.decode(packet, sha256:hash, maxElapsedDeciseconds:limit)
        try db.transaction {
            guard try !tombstoned(key,id) else { throw ArchiveError.conflict }
            if let row = try db.query("SELECT start_ms,end_ms,kind FROM routes WHERE account_key=? AND workout_id=?",args(key,id)).first {
                guard row == [.int(start),.int(end),.text(kind)],
                      try ActivityRoutePacket.encode(segments(accountKey:key,workoutId:id)) == packet
                else { throw ArchiveError.conflict }
            } else {
                let total = try int(db.query("SELECT count(*) FROM route_points")[0][0])
                guard total + Int64(points.reduce(0) { $0 + $1.count }) <= Int64(maxArchivePoints)
                else { throw ArchiveError.full }
                try db.execute("INSERT INTO routes(account_key,workout_id,start_ms,end_ms,kind,delivered) VALUES(?,?,?,?,?,1)",
                    args(key,id) + [.int(start),.int(end),.text(kind)])
                var seq: Int64 = 0
                for (segment, run) in points.enumerated() {
                    for p in run {
                        try db.execute("INSERT INTO route_points(account_key,workout_id,seq,segment,lat,lon,elapsed,accuracy) VALUES(?,?,?,?,?,?,?,?)",
                            args(key,id) + [.int(seq),.int(Int64(segment)),.int(Int64(p.latitudeE7)),.int(Int64(p.longitudeE7)),
                                            .int(Int64(p.elapsedDeciseconds)),.int(Int64(p.accuracyDm))])
                        seq += 1
                    }
                }
            }
            try db.execute("UPDATE routes SET delivered=1 WHERE account_key=? AND workout_id=?",args(key,id))
        }
    }

    public func markDelivered(accountKey key: String, workoutId id: String, sha256: String) throws {
        try check(key,id)
        let packet = try ActivityRoutePacket.encode(segments(accountKey:key,workoutId:id))
        guard ActivityRoutePacket.digest(packet) == sha256 else { throw ArchiveError.conflict }
        try db.execute("UPDATE routes SET delivered=1 WHERE account_key=? AND workout_id=?",args(key,id))
    }

    public func delete(accountKey key: String, workoutId id: String) throws {
        try check(key,id)
        try db.transaction {
            try db.execute("INSERT OR IGNORE INTO route_tombstones(account_key,workout_id) VALUES(?,?)",args(key,id))
            try db.execute("DELETE FROM route_points WHERE account_key=? AND workout_id=?",args(key,id))
            try db.execute("DELETE FROM routes WHERE account_key=? AND workout_id=?",args(key,id))
        }
    }

    /// Invoked only by the durable account-cleanup queue. Sign-out preserves
    /// undelivered routes, hidden by binding; deletion erases every route.
    public func clearAccount(_ key: String, wipe: Bool) throws {
        guard key.count == 64, key.allSatisfy({ "0123456789abcdef".contains($0) }) else { throw ArchiveError.invalid }
        try db.transaction {
            // Keep the revocation watermark even across rebind; an older
            // queued grant must not turn exchange back on.
            try db.execute("UPDATE background_route_grants SET enabled=0 WHERE account_key=?", [.text(key)])
            try db.execute("DELETE FROM background_route_attempts WHERE account_key=?", [.text(key)])
            if wipe {
                try db.execute("DELETE FROM background_route_grants WHERE account_key=?", [.text(key)])
                try db.execute("DELETE FROM route_points WHERE account_key=?", [.text(key)])
                try db.execute("DELETE FROM routes WHERE account_key=?", [.text(key)])
                try db.execute("DELETE FROM route_tombstones WHERE account_key=?", [.text(key)])
            } else {
                try db.execute("DELETE FROM route_points WHERE account_key=? AND workout_id IN (SELECT workout_id FROM routes WHERE account_key=? AND delivered=1)", [.text(key),.text(key)])
                try db.execute("DELETE FROM routes WHERE account_key=? AND delivered=1", [.text(key)])
            }
        }
    }
}


/// Closed control/metadata contract for the paired route channel. Never
/// serialized into the workout or live-state protocols.
public struct RouteWire: Equatable {
    public let type: String
    public let accountKey: String
    public let epoch: String
    public let transferId: String
    public let workoutId: String
    public let origin: String?
    public let kind: String?
    public let start: Int64?
    public let end: Int64?
    public let digest: String?
    public let size: Int?
    public let enabled: Bool?
    public let sentAtMs: Int64?

    public init(json: String) throws {
        guard json.utf8.count <= 2048,
              let object = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]
        else { throw WatchRouteArchive.ArchiveError.invalid }
        let base: Set<String> = ["v","type","account_key","epoch","transfer_id","workout_id"]
        let detail: Set<String> = ["origin","kind","start_ms","end_ms","sha256","size"]
        guard let type = object["type"] as? String,
              let key = object["account_key"] as? String,
              key.count == 64, key.allSatisfy({ "0123456789abcdef".contains($0) }),
              let epoch = object["epoch"] as? String, Self.uuid(epoch),
              let transfer = object["transfer_id"] as? String, Self.uuid(transfer),
              let workout = object["workout_id"] as? String, Self.uuid(workout),
              Self.integer(object["v"]) == 1
        else { throw WatchRouteArchive.ArchiveError.invalid }
        self.type = type
        accountKey = key
        self.epoch = epoch
        transferId = transfer
        workoutId = workout
        if type == "hello" {
            guard Set(object.keys) == base.union(["enabled","sent_at_ms"]),
                  let enabled = object["enabled"] as? NSNumber,
                  CFGetTypeID(enabled) == CFBooleanGetTypeID(),
                  let sent = Self.integer(object["sent_at_ms"]), sent >= 0
            else { throw WatchRouteArchive.ArchiveError.invalid }
            self.enabled = enabled.boolValue
            sentAtMs = sent
            origin = nil; kind = nil; start = nil; end = nil; digest = nil; size = nil
        } else if type == "delete" || type == "deleted" {
            guard Set(object.keys) == base else { throw WatchRouteArchive.ArchiveError.invalid }
            enabled = nil; sentAtMs = nil; origin = nil; kind = nil; start = nil; end = nil; digest = nil; size = nil
        } else {
            guard ["manifest","request","file","receipt"].contains(type),
                  Set(object.keys) == base.union(detail),
                  let origin = object["origin"] as? String, ["northstar_phone","beyondrep_watch"].contains(origin),
                  let kind = object["kind"] as? String, ["walk","run","cycle","hike"].contains(kind),
                  let start = Self.integer(object["start_ms"]), let end = Self.integer(object["end_ms"]),
                  start >= 0, end >= start, (end-start)/100 <= Int64(ActivityRoutePacket.maxElapsedDeciseconds)
            else { throw WatchRouteArchive.ArchiveError.invalid }
            let hash = object["sha256"] as? String
            let count = Self.integer(object["size"])
            if type == "manifest" && object["sha256"] is NSNull && object["size"] is NSNull {
                digest = nil; size = nil
            } else {
                guard let hash, hash.count == 64, hash.allSatisfy({ "0123456789abcdef".contains($0) }),
                      let count, (36...Int64(ActivityRoutePacket.maxBytes)).contains(count)
                else { throw WatchRouteArchive.ArchiveError.invalid }
                digest = hash; size = Int(count)
            }
            self.origin = origin; self.kind = kind; self.start = start; self.end = end; enabled = nil; sentAtMs = nil
        }
    }

    private static func uuid(_ value: String) -> Bool {
        UUID(uuidString:value) != nil && value == value.lowercased() && value.count == 36
    }

    private static func integer(_ value: Any?) -> Int64? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              number.doubleValue.isFinite,
              abs(number.doubleValue) <= 9_007_199_254_740_991,
              number.doubleValue.rounded(.towardZero) == number.doubleValue
        else { return nil }
        return number.int64Value
    }

    public func sameWorkout(_ other: RouteWire) -> Bool {
        accountKey == other.accountKey && epoch == other.epoch && transferId == other.transferId &&
            workoutId == other.workoutId && origin == other.origin && kind == other.kind &&
            start == other.start && end == other.end
    }

    public func json(type next: String, packet: Data? = nil) throws -> String {
        var raw: [String: Any] = ["v":1,"type":next,"account_key":accountKey,"epoch":epoch,
                                  "transfer_id":transferId,"workout_id":workoutId]
        if next != "delete" && next != "deleted" {
            guard let origin, let kind, let start, let end else { throw WatchRouteArchive.ArchiveError.invalid }
            raw["origin"] = origin; raw["kind"] = kind; raw["start_ms"] = start; raw["end_ms"] = end
            raw["sha256"] = packet.map(ActivityRoutePacket.digest) ?? digest
            raw["size"] = packet?.count ?? size
        }
        let result = String(decoding: try JSONSerialization.data(withJSONObject: raw), as: UTF8.self)
        _ = try RouteWire(json:result)
        return result
    }
}
