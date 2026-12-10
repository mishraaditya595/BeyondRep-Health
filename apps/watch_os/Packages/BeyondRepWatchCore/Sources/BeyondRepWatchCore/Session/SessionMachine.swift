import Foundation

public enum SessionError: Error, Equatable {
    case invalidTransition
    case unknownSet
    case invalidCommand
}

/// The watch's session rules: it turns user actions and phone commands into the
/// next `workout_sync/v2` event, or throws. It holds no storage; the caller
/// commits the returned event and the new state together (see `WatchJournal`).
public struct SessionMachine {
    private enum Phase { case notStarted, active, paused, completed, abandoned }

    public let sessionId: String
    public let workoutId: String
    public let owner: String
    public let accountKey: String
    public let deviceId: String
    public let timeZone: String
    private let clock: () -> Date
    private let makeId: () -> String
    private var phase = Phase.notStarted
    private var nextSequence = 0
    private var lastEventForSet: [String: String] = [:]
    private var loggedSets: Set<String> = []
    private var appliedCommandIds: Set<String> = []
    public private(set) var events: [WorkoutEventV2] = []

    public init(
        sessionId: String, workoutId: String = UUID().uuidString.lowercased(), owner: String,
        accountKey: String, deviceId: String, clock: @escaping () -> Date, timeZone: String,
        makeId: @escaping () -> String = { UUID().uuidString.lowercased() }
    ) {
        self.sessionId = sessionId
        self.workoutId = workoutId
        self.owner = owner
        self.accountKey = accountKey
        self.deviceId = deviceId
        self.clock = clock
        self.timeZone = timeZone
        self.makeId = makeId
    }

    /// Rebuilds a machine from the events a journal stored, so a session survives
    /// a restart: phase, next sequence number and the last event per set come
    /// from `events`. `appliedCommandIds` are the phone commands already applied.
    public init(
        restoring events: [WorkoutEventV2], owner: String, accountKey: String, deviceId: String,
        clock: @escaping () -> Date, timeZone: String,
        appliedCommandIds: Set<String> = [],
        makeId: @escaping () -> String = { UUID().uuidString.lowercased() }
    ) throws {
        var seen = Set<String>()
        let ordered = events.filter { seen.insert($0.header.eventId).inserted }
            .sorted { $0.header.sequence < $1.header.sequence }
        guard let first = ordered.first else { throw SessionError.invalidTransition }
        self.init(
            sessionId: first.header.sessionId, workoutId: first.header.workoutId, owner: owner,
            accountKey: accountKey, deviceId: deviceId, clock: clock, timeZone: timeZone, makeId: makeId)
        self.events = ordered
        self.appliedCommandIds = Set(appliedCommandIds.map { $0.lowercased() })
        nextSequence = (ordered.map { $0.header.sequence }.max() ?? -1) + 1
        for event in ordered {
            let id = event.header.eventId
            switch event {
            case .setLogged(_, let values), .setCorrected(_, let values, _):
                lastEventForSet[values.setId] = id
                loggedSets.insert(values.setId)
            case .setSkipped(_, let setId):
                lastEventForSet[setId] = id
                loggedSets.remove(setId)
            default: break
            }
        }
        switch replay(ordered).status {
        case "paused": phase = .paused
        case "completed": phase = .completed
        case "abandoned": phase = .abandoned
        default: phase = .active
        }
    }

    /// `notStarted`, `active`, `paused`, `completed` or `abandoned`.
    public var status: String { "\(phase)" }

    /// Equals `replay(events)`.
    public var state: ReplayedWorkout { replay(events) }

    private func timestamp() -> String {
        ISO8601DateFormatter().string(from: clock())
    }

    private mutating func header() -> EventHeader {
        defer { nextSequence += 1 }
        let now = timestamp()
        return EventHeader(
            eventId: makeId(), workoutId: workoutId, sessionId: sessionId, originDeviceId: deviceId,
            sequence: nextSequence, occurredAtUtc: now, recordedAtUtc: now, timeZone: timeZone)
    }

    private mutating func emit(_ make: (EventHeader) -> WorkoutEventV2) -> WorkoutEventV2 {
        let event = make(header())
        events.append(event)
        return event
    }

    private func require(_ allowed: Phase...) throws {
        guard allowed.contains(phase) else { throw SessionError.invalidTransition }
    }

    /// The `workout_started` event followed by one `exercise_added` per exercise.
    public mutating func start(
        name: String, planId: String? = nil, programDay: (programId: String, localDate: String)? = nil,
        exercises: [ExerciseAddedPayload] = []
    ) throws -> [WorkoutEventV2] {
        try require(.notStarted)
        phase = .active
        let payload = WorkoutStartedPayload(
            name: name, owner: owner, accountKey: accountKey, planId: planId,
            programId: programDay?.programId, programLocalDate: programDay?.localDate)
        var out = [emit { .workoutStarted($0, payload) }]
        for exercise in exercises { out.append(emit { .exerciseAdded($0, exercise) }) }
        return out
    }

    /// Adds an exercise during a session (the person picked one on the watch).
    public mutating func addExercise(_ exercise: ExerciseAddedPayload) throws -> WorkoutEventV2 {
        try require(.active, .paused)
        return emit { .exerciseAdded($0, exercise) }
    }

    /// Logs a set. A set that is already logged gets a `set_corrected` that
    /// supersedes its last event instead of a second `set_logged`.
    public mutating func log(set: SetValues) throws -> WorkoutEventV2 {
        try require(.active)
        guard set.reps != nil || set.durationSeconds != nil else { throw SessionError.invalidCommand }
        try Self.requireValidDrops(set)
        if loggedSets.contains(set.setId) { return try correct(setId: set.setId, values: set) }
        let event = emit { .setLogged($0, set) }
        lastEventForSet[set.setId] = event.header.eventId
        loggedSets.insert(set.setId)
        return event
    }

    /// Only a working reps set may carry 1 to 5 drops, the same rule the contract and the phone enforce.
    private static func requireValidDrops(_ set: SetValues) throws {
        if set.drops.isEmpty { return }
        let valid = set.kind == "working" && set.reps != nil && set.durationSeconds == nil
            && set.drops.count <= maxSetDrops
            && set.drops.allSatisfy { (1...10_000).contains($0.reps) && (0...100_000_000).contains($0.loadGrams) }
        if !valid { throw SessionError.invalidCommand }
    }

    public mutating func correct(setId: String, values: SetValues) throws -> WorkoutEventV2 {
        try require(.active)
        guard values.reps != nil || values.durationSeconds != nil else { throw SessionError.invalidCommand }
        try Self.requireValidDrops(values)
        guard let previous = lastEventForSet[setId], values.setId == setId else {
            throw SessionError.unknownSet
        }
        loggedSets.insert(setId)
        let event = emit { .setCorrected($0, values, supersedesEventId: previous) }
        lastEventForSet[setId] = event.header.eventId
        return event
    }

    public mutating func skip(setId: String) throws -> WorkoutEventV2 {
        try require(.active)
        let event = emit { .setSkipped($0, setId: setId) }
        lastEventForSet[setId] = event.header.eventId
        loggedSets.remove(setId)
        return event
    }

    public mutating func startRest(seconds: Int) throws -> WorkoutEventV2 {
        try require(.active)
        guard (1...3600).contains(seconds) else { throw SessionError.invalidCommand }
        let deadline = ISO8601DateFormatter().string(from: clock().addingTimeInterval(TimeInterval(seconds)))
        return emit { .restStarted($0, seconds: seconds, deadlineUtc: deadline) }
    }

    public mutating func clearRest() throws -> WorkoutEventV2 {
        try require(.active)
        return emit { .restCleared($0) }
    }

    public mutating func pause() throws -> WorkoutEventV2 {
        try require(.active)
        phase = .paused
        return emit { .workoutPaused($0) }
    }

    public mutating func resume() throws -> WorkoutEventV2 {
        try require(.paused)
        phase = .active
        return emit { .workoutResumed($0) }
    }

    public mutating func complete() throws -> WorkoutEventV2 {
        try require(.active, .paused)
        phase = .completed
        return emit { .workoutCompleted($0) }
    }

    public mutating func abandon() throws -> WorkoutEventV2 {
        try require(.active, .paused)
        phase = .abandoned
        return emit { .workoutAbandoned($0) }
    }

    /// Maps a phone command to the same methods a watch tap uses. Delivery is
    /// at least once, so a command id that was already applied returns `nil` and
    /// changes nothing. Persist the id with the event (`WatchJournal.record`).
    @discardableResult
    public mutating func apply(command: SessionCommand) throws -> WorkoutEventV2? {
        guard command.sessionId == sessionId else { throw SessionError.invalidCommand }
        let commandId = command.commandId.lowercased()
        if appliedCommandIds.contains(commandId) { return nil }
        let event = try run(command)
        appliedCommandIds.insert(commandId)
        return event
    }

    private mutating func run(_ command: SessionCommand) throws -> WorkoutEventV2 {
        switch command.command {
        case "log_set":
            guard let set = command.set else { throw SessionError.invalidCommand }
            return try log(set: set)
        case "correct_set":
            guard let set = command.set else { throw SessionError.invalidCommand }
            return try correct(setId: set.setId, values: set)
        case "skip_set":
            guard let set = command.set else { throw SessionError.invalidCommand }
            return try skip(setId: set.setId)
        case "start_rest":
            guard let seconds = command.restSeconds else { throw SessionError.invalidCommand }
            return try startRest(seconds: seconds)
        case "clear_rest": return try clearRest()
        case "pause": return try pause()
        case "resume": return try resume()
        case "finish": return try complete()
        case "discard": return try abandon()
        default: throw SessionError.invalidCommand
        }
    }
}

/// Standalone activity state, independent of strength events and HealthKit.
/// Native distance is a cumulative measured summary; missing never means zero.
public struct ActivitySession: Codable, Equatable {
    public enum Kind: String, Codable, CaseIterable {
        case walk, run, cycle, hike
    }

    public enum DistanceSource: String, Codable {
        case gps, typed
        case platformMeasured = "platform_measured"
    }

    public enum Phase: String, Codable {
        case active, paused, finishing, completed, discarded
    }

    public let id: String
    public let accountKey: String
    public let kind: Kind
    public let indoor: Bool
    public let startedAtMs: Int64
    public let offsetMinutes: Int
    public let completionMessageId: String
    public private(set) var revision = 0
    public private(set) var phase = Phase.active
    public private(set) var lastAtMs: Int64
    public private(set) var pausedAtMs: Int64?
    public private(set) var pausedMs: Int64 = 0
    public private(set) var endedAtMs: Int64?
    public private(set) var distanceMeters: Int?
    public private(set) var distanceSource: DistanceSource?
    public private(set) var healthkitWorkoutUuid: String?

    public init(
        id: String, accountKey: String, kind: Kind, indoor: Bool,
        startedAtMs: Int64, offsetMinutes: Int, completionMessageId: String
    ) throws {
        guard UUID(uuidString: id) != nil, UUID(uuidString: completionMessageId) != nil,
            accountKey.count == 64, accountKey.allSatisfy({ "0123456789abcdef".contains($0) }),
            !(kind == .hike && indoor), (-840...840).contains(offsetMinutes), startedAtMs >= 0
        else { throw SessionError.invalidTransition }
        self.id = id.lowercased()
        self.accountKey = accountKey
        self.kind = kind
        self.indoor = indoor
        self.startedAtMs = startedAtMs
        self.lastAtMs = startedAtMs
        self.offsetMinutes = offsetMinutes
        self.completionMessageId = completionMessageId.lowercased()
    }

    public var name: String {
        if kind == .hike { return "Hike" }
        return (indoor ? "Indoor " : "Outdoor ") + kind.rawValue
    }

    /// Elapsed unpaused time. No guessed automatic-pause or sensor time.
    public func movingSeconds(atMs: Int64) -> Int {
        let end = endedAtMs ?? max(startedAtMs, atMs)
        let openPause = pausedAtMs.map { max(0, end - $0) } ?? 0
        return Int(min(9_999_999, max(0, end - startedAtMs - pausedMs - openPause) / 1000))
    }

    private mutating func advance(atMs: Int64) throws {
        guard atMs >= lastAtMs, revision < Int.max else { throw SessionError.invalidTransition }
        lastAtMs = atMs
        revision += 1
    }

    public mutating func checkpoint(atMs: Int64, distanceMeters: Int?, source: DistanceSource?) throws {
        guard phase == .active || phase == .paused,
            (distanceMeters == nil) == (source == nil),
            distanceMeters.map({ (1...1_000_000).contains($0) }) ?? true,
            !(indoor && source == .gps)
        else { throw SessionError.invalidTransition }
        // A transient missing sample must not erase a previously measured
        // distance. A delayed sample cannot regress a cumulative source.
        if let distanceMeters, let source {
            if let previous = self.distanceMeters, self.distanceSource == source, distanceMeters < previous {
                throw SessionError.invalidTransition
            }
        }
        try advance(atMs: atMs)
        if let distanceMeters, let source {
            self.distanceMeters = distanceMeters
            self.distanceSource = source
        }
    }

    public mutating func pause(atMs: Int64) throws {
        guard phase == .active else { throw SessionError.invalidTransition }
        try advance(atMs: atMs)
        phase = .paused
        pausedAtMs = atMs
    }

    public mutating func resume(atMs: Int64) throws {
        guard phase == .paused, let pausedAtMs else { throw SessionError.invalidTransition }
        try advance(atMs: atMs)
        pausedMs += atMs - pausedAtMs
        self.pausedAtMs = nil
        phase = .active
    }

    /// Persist finishing before attempting the single HealthKit save.
    public mutating func finish(atMs: Int64) throws {
        guard phase == .active || phase == .paused else { throw SessionError.invalidTransition }
        try advance(atMs: atMs)
        if let pausedAtMs { pausedMs += atMs - pausedAtMs }
        pausedAtMs = nil
        endedAtMs = atMs
        phase = .finishing
    }

    public mutating func discard(atMs: Int64) throws {
        guard phase == .active || phase == .paused else { throw SessionError.invalidTransition }
        try advance(atMs: atMs)
        endedAtMs = atMs
        pausedAtMs = nil
        distanceMeters = nil
        distanceSource = nil
        phase = .discarded
    }

    mutating func complete(healthkitWorkoutUuid: String?) throws {
        guard phase == .finishing,
            healthkitWorkoutUuid.map({ UUID(uuidString: $0) != nil }) ?? true
        else { throw SessionError.invalidTransition }
        try advance(atMs: lastAtMs)
        self.healthkitWorkoutUuid = healthkitWorkoutUuid?.lowercased()
        phase = .completed
    }

    private func iso(_ ms: Int64) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter.string(from: Date(timeIntervalSince1970: Double(ms) / 1000))
    }

    /// Latest-wins activity snapshot. Finishing is shown as paused until the
    /// completion and its outbox record are durable; no premature saved state.
    public func liveMessage(
        atMs: Int64, messageId: String,
        appliedCommandIds: [String] = [], rejectedCommands: [SessionStateBuilder.Rejection] = []
    ) throws -> WatchMessage {
        let status = phase == .completed || phase == .discarded
            ? "ended" : phase == .active ? "active" : "paused"
        let now = max(atMs, lastAtMs)
        let moving = movingSeconds(atMs: now)
        var metrics: [String: Any] = [
            "kind": kind.rawValue, "indoor": indoor, "moving_seconds": moving,
        ]
        if let distanceMeters {
            metrics["distance_meters"] = distanceMeters
            if moving > 0 {
                if kind == .cycle {
                    let speed = Double(distanceMeters) / Double(moving)
                    if speed <= 100 { metrics["speed_meters_per_second"] = speed }
                } else {
                    let pace = Int((Double(moving) * 1000 / Double(distanceMeters)).rounded())
                    if (1...9_999_999).contains(pace) { metrics["pace_seconds_per_km"] = pace }
                }
            }
        }
        var raw: [String: Any] = [
            "session_id": id, "owner": "watch", "status": status, "name": name,
            "started_at_utc": iso(startedAtMs), "last_sequence": revision,
            "exercises": [], "activity": metrics,
        ]
        if status == "ended" { raw["end_reason"] = phase == .completed ? "completed" : "discarded" }
        if status == "paused" { raw["paused_at_utc"] = iso(pausedAtMs ?? endedAtMs ?? lastAtMs) }
        if pausedMs > 0 { raw["paused_seconds"] = Int(pausedMs / 1000) }
        if !appliedCommandIds.isEmpty { raw["applied_command_ids"] = Array(appliedCommandIds.suffix(20)) }
        if !rejectedCommands.isEmpty {
            raw["rejected_commands"] = rejectedCommands.suffix(20).map {
                ["command_id": $0.commandId, "reason": $0.reason]
            }
        }
        let message = WatchMessage(messageId: messageId, sentAtUtc: iso(now), accountKey: accountKey,
                                   body: .sessionState(sessionId: id, raw: raw))
        return try WatchMessage(json: message.jsonData())
    }

    /// Stable final summary; no route, raw health samples, or program day.
    public func completionMessage() throws -> WatchMessage {
        guard phase == .completed, let end = endedAtMs else { throw SessionError.invalidTransition }
        let activity: [String: Any] = [
            "kind": kind.rawValue, "indoor": indoor,
            "distance_meters": distanceMeters.map { $0 as Any } ?? NSNull(),
            "distance_source": distanceSource.map { $0.rawValue as Any } ?? NSNull(),
            "moving_seconds": movingSeconds(atMs: end), "effort": NSNull(),
        ]
        let workout: [String: Any] = [
            "schema_version": 1, "workout_id": id, "origin": "beyondrep_watch", "status": "completed",
            "name": name, "started_at_utc": iso(startedAtMs), "completed_at_utc": iso(end),
            "original_offset_minutes": offsetMinutes, "exercises": [], "activity": activity,
        ]
        var raw: [String: Any] = ["workout": workout, "last_sequence": revision]
        if let healthkitWorkoutUuid { raw["healthkit_workout_uuid"] = healthkitWorkoutUuid }
        let message = WatchMessage(
            messageId: completionMessageId, sentAtUtc: iso(end), accountKey: accountKey,
            body: .completedWorkout(workoutId: id, lastSequence: revision, healthkitWorkoutUuid: healthkitWorkoutUuid, raw: raw))
        return try WatchMessage(json: message.jsonData())
    }
}
