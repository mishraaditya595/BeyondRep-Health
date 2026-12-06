import Foundation

/// What the watch complications read: the file `<App Group>/complications/snapshot.json`
/// (`ComplicationStore`), written by the watch app. It is the only place
/// watch health values are kept on disk, and only for one local date.
/// Missing values are absent (nil), never 0.
public struct ComplicationSnapshot: Codable, Equatable {
    public struct Health: Codable, Equatable {
        public var asOfUtc: String?
        public var energyScore: Int?
        public var energyBand: String?
        public var asleepMinutes: Int?
        /// The phone's sleep score; only with the phone's sleep minutes.
        public var sleepScore: Int?
        public var restingHrBpm: Int?
        public var hrvMs: Int?
        public var steps: Int?
        public var activeKcal: Int?

        enum CodingKeys: String, CodingKey {
            case asOfUtc = "as_of_utc"
            case energyScore = "energy_score"
            case energyBand = "energy_band"
            case asleepMinutes = "asleep_minutes"
            case sleepScore = "sleep_score"
            case restingHrBpm = "resting_hr_bpm"
            case hrvMs = "hrv_ms"
            case steps
            case activeKcal = "active_kcal"
        }

        var hasValue: Bool {
            energyScore != nil || asleepMinutes != nil || restingHrBpm != nil || hrvMs != nil || steps != nil
                || activeKcal != nil
        }
    }

    /// The phone's workout for a local date (`plans_snapshot.today`).
    public struct Today: Codable, Equatable {
        public var localDate: String
        public var title: String
        /// Counts of the matching `plans[]` entry; nil when it is not listed.
        public var exerciseCount: Int?
        public var setCount: Int?

        enum CodingKeys: String, CodingKey {
            case localDate = "local_date"
            case title
            case exerciseCount = "exercise_count"
            case setCount = "set_count"
        }
    }

    public struct Week: Codable, Equatable {
        public var weekStartLocalDate: String
        public var workoutsDone: Int
        public var target: Int?
        /// Sunday first.
        public var dayCounts: [Int]

        enum CodingKeys: String, CodingKey {
            case weekStartLocalDate = "week_start_local_date"
            case workoutsDone = "workouts_done"
            case target
            case dayCounts = "day_counts"
        }
    }

    public struct Group: Codable, Equatable {
        public var group: String
        public var loadMilli: Int
        public var recovered: Bool

        public init(group: String, loadMilli: Int, recovered: Bool) {
            self.group = group
            self.loadMilli = loadMilli
            self.recovered = recovered
        }

        enum CodingKeys: String, CodingKey {
            case group
            case loadMilli = "load_milli"
            case recovered
        }
    }

    /// `plans_snapshot.training` (no health values).
    public struct Training: Codable, Equatable {
        public var localDate: String
        public var week: Week?
        public var recovery: [Group]
        public var nextPosition: Int?
        public var roundLength: Int?

        enum CodingKeys: String, CodingKey {
            case localDate = "local_date"
            case week
            case recovery
            case nextPosition = "next_position"
            case roundLength = "round_length"
        }
    }

    /// The watch's own running session; Resume shows it for under 6 hours.
    public struct Session: Codable, Equatable {
        public var title: String
        public var startedAtUtc: String

        public init(title: String, startedAtUtc: String) {
            self.title = title
            self.startedAtUtc = startedAtUtc
        }

        enum CodingKeys: String, CodingKey {
            case title
            case startedAtUtc = "started_at_utc"
        }
    }

    public static let currentVersion = 1

    public var version: Int
    public var accountKey: String
    /// The local date the health values are for.
    public var localDate: String
    /// The next local midnight after writing, as `yyyy-MM-ddTHH:mm:ssZ`.
    public var expiresAtUtc: String
    public var uses24h: Bool
    public var health: Health?
    public var today: Today?
    public var training: Training?
    public var session: Session?

    enum CodingKeys: String, CodingKey {
        case version
        case accountKey = "account_key"
        case localDate = "local_date"
        case expiresAtUtc = "expires_at_utc"
        case uses24h = "uses_24h"
        case health
        case today
        case training
        case session
    }

    private static func int(_ value: Any?) -> Int? { HealthMerge.int(value) }

    /// The snapshot for `now` in `timeZone`. Phone health counts only when
    /// its `local_date` is today, and `watch` only when it is for today; the
    /// two merge as on the glance (`HealthMerge`). `healthBody` and
    /// `plansBody` are the raw `health_snapshot` and `plans_snapshot` bodies.
    public static func make(
        accountKey: String, healthBody: [String: Any]?, plansBody: [String: Any]?, watch: WatchHealth?,
        session: Session?, now: Date, timeZone: TimeZone, uses24h: Bool
    ) -> ComplicationSnapshot {
        let calendar = LocalDay.calendar(timeZone)
        let today = LocalDay.string(now, calendar: calendar)
        let phone: [String: Any]? = healthBody.flatMap { $0["local_date"] as? String == today ? $0 : nil }
        let device: WatchHealth? = watch.flatMap { $0.localDate == today ? $0 : nil }
        let merged = HealthMerge.today(snapshot: phone, watch: device)
        let readiness = phone?["readiness"] as? [String: Any]
        let phoneSleep = phone?["sleep"] as? [String: Any]
        let health = Health(
            asOfUtc: phone?["as_of_utc"] as? String,
            energyScore: int(readiness?["score"]),
            energyBand: readiness?["band"] as? String,
            asleepMinutes: merged.sleepMinutes,
            sleepScore: int(phoneSleep?["asleep_minutes"]) == nil ? nil : int(phoneSleep?["score"]),
            restingHrBpm: merged.restingHr,
            hrvMs: merged.hrv,
            steps: merged.steps,
            activeKcal: int(phone?["active_energy_kcal"]))

        let startOfDay = calendar.startOfDay(for: now)
        let midnight = calendar.date(byAdding: .day, value: 1, to: startOfDay) ?? now
        return ComplicationSnapshot(
            version: currentVersion, accountKey: accountKey, localDate: today,
            expiresAtUtc: utcText(midnight), uses24h: uses24h,
            health: health.hasValue ? health : nil,
            today: todayEntry(plansBody), training: trainingEntry(plansBody?["training"] as? [String: Any]),
            session: session)
    }

    static func utcText(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(identifier: "UTC")
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    private static func todayEntry(_ plans: [String: Any]?) -> Today? {
        guard let raw = plans?["today"] as? [String: Any], let localDate = raw["local_date"] as? String,
            let title = raw["label"] as? String
        else { return nil }
        let planId = raw["plan_id"] as? String
        var exercises: Int?
        var sets: Int?
        for case let plan as [String: Any] in plans?["plans"] as? [Any] ?? [] where plan["plan_id"] as? String == planId {
            let list = plan["exercises"] as? [Any] ?? []
            exercises = list.count
            sets = list.reduce(0) { sum, exercise in
                sum + (((exercise as? [String: Any])?["sets"] as? [Any])?.count ?? 0)
            }
            break
        }
        return Today(localDate: localDate, title: title, exerciseCount: exercises, setCount: sets)
    }

    private static func trainingEntry(_ raw: [String: Any]?) -> Training? {
        guard let raw, let localDate = raw["local_date"] as? String else { return nil }
        var week: Week?
        if let w = raw["week"] as? [String: Any], let start = w["week_start_local_date"] as? String,
            let done = int(w["workouts_done"])
        {
            week = Week(
                weekStartLocalDate: start, workoutsDone: done, target: int(w["target"]),
                dayCounts: (w["day_counts"] as? [Any] ?? []).compactMap { int($0) })
        }
        let recovery: [Group] = (raw["recovery"] as? [Any] ?? []).compactMap { item in
            guard let g = item as? [String: Any], let name = g["group"] as? String,
                let load = int(g["load_milli"]), let recovered = g["recovered"] as? Bool
            else { return nil }
            return Group(group: name, loadMilli: load, recovered: recovered)
        }
        return Training(
            localDate: localDate, week: week, recovery: recovery, nextPosition: int(raw["next_position"]),
            roundLength: int(raw["round_length"]))
    }
}
