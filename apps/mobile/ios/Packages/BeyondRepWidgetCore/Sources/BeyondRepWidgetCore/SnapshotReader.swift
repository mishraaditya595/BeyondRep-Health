import Foundation

/// Strict reader for contracts/widget_snapshot/v1. Read-only: it never writes, copies or logs the
/// snapshot (ADR-0024). Any violation (unknown key, wrong type, null, out-of-range value, bad
/// cross-field rule, size over the cap) or I/O error gives nil, which callers show as "no data".
public enum SnapshotReader {
    private static let maxBytes = 8192

    public static func parse(_ data: Data) -> Snapshot? {
        if data.count > maxBytes { return nil }
        guard let raw = try? JSONSerialization.jsonObject(with: data, options: []) else { return nil }
        return try? snapshot(raw)
    }

    public static func read(url: URL) -> Snapshot? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        // Read one byte past the cap so an oversized file is rejected without loading all of it.
        guard let data = try? handle.read(upToCount: maxBytes + 1) else { return nil }
        return parse(data)
    }

    // MARK: - Helpers

    private struct Invalid: Error {}

    private static func fail() -> Invalid { Invalid() }

    private struct Obj {
        let dict: [String: Any]

        init(_ raw: Any?, required: Set<String>, optional: Set<String> = []) throws {
            guard let dict = raw as? [String: Any] else { throw Invalid() }
            for key in dict.keys where !required.contains(key) && !optional.contains(key) {
                throw Invalid()
            }
            for key in required where dict[key] == nil { throw Invalid() }
            self.dict = dict
        }

        func has(_ key: String) -> Bool { dict[key] != nil }

        private static func isBool(_ n: NSNumber) -> Bool {
            CFGetTypeID(n) == CFBooleanGetTypeID()
        }

        /// True only when the pattern matches the whole string (ICU `$` also matches before a
        /// trailing newline).
        private static func matches(_ value: String, _ pattern: String) -> Bool {
            guard let range = value.range(of: pattern, options: .regularExpression) else { return false }
            return range == value.startIndex..<value.endIndex
        }

        func string(_ key: String, min: Int = 0, max: Int = Int.max) throws -> String {
            guard let value = dict[key] as? String, !(dict[key] is NSNumber) else { throw Invalid() }
            let n = value.unicodeScalars.count  // JSON Schema counts code points
            if n < min || n > max { throw Invalid() }
            return value
        }

        func bool(_ key: String) throws -> Bool {
            guard let n = dict[key] as? NSNumber, Obj.isBool(n) else { throw Invalid() }
            return n.boolValue
        }

        /// An integer token only: rejects booleans, fractions (even 1.0) and out-of-range values.
        func int64(_ key: String, min: Int64, max: Int64) throws -> Int64 {
            guard let n = dict[key] as? NSNumber, !Obj.isBool(n) else { throw Invalid() }
            switch String(cString: n.objCType) {
            case "c", "s", "i", "l", "q", "C", "S", "I", "L": break
            case "Q": if n.uint64Value > UInt64(Int64.max) { throw Invalid() }
            default: throw Invalid()
            }
            let v = n.int64Value
            if v < min || v > max { throw Invalid() }
            return v
        }

        func int(_ key: String, _ min: Int, _ max: Int) throws -> Int {
            Int(try int64(key, min: Int64(min), max: Int64(max)))
        }

        func optInt(_ key: String, _ min: Int, _ max: Int) throws -> Int? {
            try has(key) ? int(key, min, max) : nil
        }

        func obj(_ key: String, required: Set<String>, optional: Set<String> = []) throws -> Obj {
            try Obj(dict[key], required: required, optional: optional)
        }

        func array(_ key: String, _ minItems: Int, _ maxItems: Int) throws -> [Any] {
            guard let a = dict[key] as? [Any] else { throw Invalid() }
            if a.count < minItems || a.count > maxItems { throw Invalid() }
            return a
        }

        func localDate(_ key: String) throws -> LocalDate {
            let v = try string(key)
            guard Obj.matches(v, "^[0-9]{4}-[0-9]{2}-[0-9]{2}$"), let d = parseDate(v) else { throw Invalid() }
            return d
        }

        func utc(_ key: String) throws -> Date {
            let v = try string(key)
            guard Obj.matches(v, "^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\\.[0-9]{3}Z$") else {
                throw Invalid()
            }
            let digits = Array(v.utf8).map { Int($0) - 48 }
            func num(_ r: Range<Int>) -> Int { r.reduce(0) { $0 * 10 + digits[$1] } }
            guard let day = parseDate(String(v.prefix(10))),
                  num(11..<13) <= 23, num(14..<16) <= 59, num(17..<19) <= 59
            else { throw Invalid() }
            var parts = DateComponents()
            parts.year = day.year
            parts.month = day.month
            parts.day = day.day
            parts.hour = num(11..<13)
            parts.minute = num(14..<16)
            parts.second = num(17..<19)
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0)!
            guard let whole = calendar.date(from: parts) else { throw Invalid() }
            return whole.addingTimeInterval(Double(num(20..<23)) / 1000.0)
        }

        func uuid(_ key: String) throws -> String {
            let v = try string(key)
            guard Obj.matches(v, "^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$") else {
                throw Invalid()
            }
            return v
        }

        func accountKey() throws -> String {
            let v = try string("account_key")
            guard Obj.matches(v, "^[0-9a-f]{64}$") else { throw Invalid() }
            return v
        }

        /// Validates the calendar date (2026-02-30 is not a date).
        private func parseDate(_ v: String) -> LocalDate? {
            let d = Array(v.utf8).map { Int($0) - 48 }
            guard d.count == 10 else { return nil }
            let year = d[0] * 1000 + d[1] * 100 + d[2] * 10 + d[3]
            let month = d[5] * 10 + d[6]
            let day = d[8] * 10 + d[9]
            let leap = (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
            let days = [31, leap ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31]
            guard (1...12).contains(month), day >= 1, day <= days[month - 1] else { return nil }
            return LocalDate(year: year, month: month, day: day)
        }
    }

    // MARK: - Sections

    private static func snapshot(_ raw: Any) throws -> Snapshot {
        let required: Set<String> = [
            "schema_version", "account_key", "generated_at_utc", "local_date", "expires_at_utc",
            "units", "locale_hints", "training",
        ]
        let o = try Obj(raw, required: required, optional: ["health"])
        if try o.int64("schema_version", min: 1, max: 1) != 1 { throw fail() }
        let accountKey = try o.accountKey()
        let generatedAt = try o.utc("generated_at_utc")
        let expiresAt = try o.utc("expires_at_utc")
        if !(expiresAt > generatedAt) { throw fail() }
        let units = try o.obj("units", required: ["load"])
        let load: LoadUnit
        switch try units.string("load") {
        case "kg": load = .kg
        case "lb": load = .lb
        default: throw fail()
        }
        let hints = try o.obj("locale_hints", required: ["uses_24h"])
        return Snapshot(
            accountKey: accountKey,
            generatedAt: generatedAt,
            localDate: try o.localDate("local_date"),
            expiresAt: expiresAt,
            load: load,
            uses24h: try hints.bool("uses_24h"),
            training: try training(o.obj("training", required: ["week"],
                optional: ["active_session", "next_workout", "recovery", "latest_workout"])),
            health: try o.has("health")
                ? health(o.obj("health", required: ["connection"],
                    optional: ["stale", "energy", "sleep", "heart", "activity", "body"]))
                : nil
        )
    }

    private static func training(_ o: Obj) throws -> Training {
        let recovery: [RecoveryGroup]
        if o.has("recovery") {
            recovery = try o.array("recovery", 1, 8).map { try recoveryGroup(Obj($0, required: ["group", "load_milli", "recovered"])) }
        } else {
            recovery = []
        }
        return Training(
            activeSession: try o.has("active_session")
                ? activeSession(o.obj("active_session", required: ["source", "kind", "title", "started_at_utc"], optional: ["paused"]))
                : nil,
            nextWorkout: try o.has("next_workout")
                ? nextWorkout(o.obj("next_workout",
                    required: ["program_uuid", "plan_uuid", "program_title", "workout_title", "position",
                               "round_length", "exercise_count", "set_count"],
                    optional: ["muscle_groups"]))
                : nil,
            week: try week(o.obj("week",
                required: ["week_start_local_date", "workouts_done", "day_counts", "training_minutes", "streak_weeks"],
                optional: ["target", "volume"])),
            recovery: recovery,
            latestWorkout: try o.has("latest_workout")
                ? latestWorkout(o.obj("latest_workout",
                    required: ["title", "finished_local_date", "duration_minutes", "set_count"]))
                : nil
        )
    }

    private static func activeSession(_ o: Obj) throws -> ActiveSession {
        let source = try o.string("source")
        if source != "phone" && source != "watch" { throw fail() }
        let kind = try o.string("kind")
        if kind != "strength" && kind != "activity" { throw fail() }
        return ActiveSession(
            source: source,
            kind: kind,
            title: try o.string("title", min: 1, max: 60),
            startedAt: try o.utc("started_at_utc"),
            paused: try o.has("paused") ? o.bool("paused") : false
        )
    }

    private static func nextWorkout(_ o: Obj) throws -> NextWorkout {
        var groups: [String] = []
        if o.has("muscle_groups") {
            for item in try o.array("muscle_groups", 1, 4) {
                guard let v = item as? String, !(item is NSNumber) else { throw fail() }
                let n = v.unicodeScalars.count
                if n < 1 || n > 24 { throw fail() }
                groups.append(v)
            }
        }
        return NextWorkout(
            programUuid: try o.uuid("program_uuid"),
            planUuid: try o.uuid("plan_uuid"),
            programTitle: try o.string("program_title", min: 1, max: 60),
            workoutTitle: try o.string("workout_title", min: 1, max: 60),
            position: try o.int("position", 1, 30),
            roundLength: try o.int("round_length", 1, 30),
            exerciseCount: try o.int("exercise_count", 0, 60),
            setCount: try o.int("set_count", 0, 600),
            muscleGroups: groups
        )
    }

    private static func week(_ o: Obj) throws -> Week {
        var counts: [Int] = []
        for item in try o.array("day_counts", 7, 7) {
            guard let n = item as? NSNumber, !isBoolean(n) else { throw fail() }
            counts.append(try integer(n, 0, 20))
        }
        return Week(
            weekStart: try o.localDate("week_start_local_date"),
            workoutsDone: try o.int("workouts_done", 0, 99),
            target: try o.optInt("target", 1, 30),
            dayCounts: counts,
            trainingMinutes: try o.int("training_minutes", 0, 10080),
            volume: try o.has("volume") ? o.int64("volume", min: 1, max: Int64.max) : nil,
            streakWeeks: try o.int("streak_weeks", 0, 520)
        )
    }

    private static func isBoolean(_ n: NSNumber) -> Bool { CFGetTypeID(n) == CFBooleanGetTypeID() }

    /// Integer check for array items (object fields go through `Obj.int64`).
    private static func integer(_ n: NSNumber, _ min: Int, _ max: Int) throws -> Int {
        switch String(cString: n.objCType) {
        case "c", "s", "i", "l", "q", "C", "S", "I", "L": break
        default: throw fail()
        }
        let v = n.int64Value
        if v < Int64(min) || v > Int64(max) { throw fail() }
        return Int(v)
    }

    private static func recoveryGroup(_ o: Obj) throws -> RecoveryGroup {
        RecoveryGroup(
            group: try o.string("group", min: 1, max: 24),
            loadMilli: try o.int("load_milli", 0, 1000),
            recovered: try o.bool("recovered")
        )
    }

    private static func latestWorkout(_ o: Obj) throws -> LatestWorkout {
        LatestWorkout(
            title: try o.string("title", min: 1, max: 60),
            finishedLocalDate: try o.localDate("finished_local_date"),
            durationMinutes: try o.int("duration_minutes", 0, 1440),
            setCount: try o.int("set_count", 0, 600)
        )
    }

    private static func health(_ o: Obj) throws -> Health {
        if try o.string("connection") != "connected" { throw fail() }
        if o.has("stale") {
            // "stale" is only ever present as true.
            if try !o.bool("stale") { throw fail() }
        }
        return Health(
            stale: o.has("stale"),
            energy: try o.has("energy") ? energy(o) : nil,
            sleep: try o.has("sleep")
                ? sleep(o.obj("sleep",
                    required: ["asleep_minutes"], optional: ["score", "deep_minutes", "rem_minutes", "core_minutes"]))
                : nil,
            heart: try o.has("heart")
                ? heart(o.obj("heart", required: [], optional: ["resting_bpm", "hrv_ms"]))
                : nil,
            activity: try o.has("activity")
                ? activity(o.obj("activity", required: [], optional: ["steps", "active_kcal"]))
                : nil,
            body: try o.has("body")
                ? body(o.obj("body", required: ["weight_kg", "measured_local_date"]))
                : nil
        )
    }

    /// `energy` has two shapes, so its key set is chosen before it is checked.
    private static func energy(_ parent: Obj) throws -> Energy {
        guard let dict = parent.dict["energy"] as? [String: Any] else { throw fail() }
        if dict["learning_days_left"] != nil {
            let o = try parent.obj("energy", required: ["learning_days_left"])
            return .learning(daysLeft: try o.int("learning_days_left", 1, 30))
        }
        let o = try parent.obj("energy", required: ["score", "band", "headline", "as_of_utc"])
        let band: Band
        switch try o.string("band") {
        case "good": band = .good
        case "fair": band = .fair
        case "low": band = .low
        default: throw fail()
        }
        return .scored(
            score: try o.int("score", 0, 100),
            band: band,
            headline: try o.string("headline", min: 1, max: 24),
            asOf: try o.utc("as_of_utc")
        )
    }

    private static func sleep(_ o: Obj) throws -> Sleep {
        Sleep(
            asleepMinutes: try o.int("asleep_minutes", 0, 1440),
            score: try o.optInt("score", 0, 100),
            deepMinutes: try o.optInt("deep_minutes", 0, 1440),
            remMinutes: try o.optInt("rem_minutes", 0, 1440),
            coreMinutes: try o.optInt("core_minutes", 0, 1440)
        )
    }

    private static func heart(_ o: Obj) throws -> Heart {
        if o.dict.isEmpty { throw fail() }
        return Heart(restingBpm: try o.optInt("resting_bpm", 25, 250), hrvMs: try o.optInt("hrv_ms", 1, 500))
    }

    private static func activity(_ o: Obj) throws -> Activity {
        if o.dict.isEmpty { throw fail() }
        return Activity(steps: try o.optInt("steps", 0, 200000), activeKcal: try o.optInt("active_kcal", 0, 20000))
    }

    private static func body(_ o: Obj) throws -> Body {
        guard let n = o.dict["weight_kg"] as? NSNumber, !isBoolean(n) else { throw fail() }
        let w = n.doubleValue
        if !(w >= 20.0 && w <= 400.0) { throw fail() }
        return Body(weightKg: w, measuredDate: try o.localDate("measured_local_date"))
    }
}
