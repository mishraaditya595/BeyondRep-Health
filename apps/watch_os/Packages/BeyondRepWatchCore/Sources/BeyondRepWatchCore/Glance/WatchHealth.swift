import Foundation

/// Sleep stages as the phone names them (`SleepStage` in
/// `sleep_nights.dart`); the raw values are the golden-case spellings.
public enum SleepStage: String, Equatable {
    case light, deep, rem
    case asleepUnspecified = "asleep_unspecified"
    case awake
    case inBed = "in_bed"
}

public struct SleepSample: Equatable {
    public let from: Date
    public let to: Date
    public let stage: SleepStage
    /// The writing app (bundle identifier); tells sources apart.
    public let sourceKey: String

    public init(from: Date, to: Date, stage: SleepStage, sourceKey: String) {
        self.from = from
        self.to = to
        self.stage = stage
        self.sourceKey = sourceKey
    }
}

public struct ValueSample: Equatable {
    public let from: Date
    public let to: Date
    public let value: Double

    public init(from: Date, to: Date, value: Double) {
        self.from = from
        self.to = to
        self.value = value
    }
}

/// The watch's own step total for today up to the moment the phone counted
/// its steps (the phone snapshot's `as_of_utc`, kept as the exact string the
/// phone sent). Lets the watch add only the steps it recorded after that.
public struct StepsBaseline: Equatable {
    public let phoneAsOfUtc: String
    public let steps: Int

    public init(phoneAsOfUtc: String, steps: Int) {
        self.phoneAsOfUtc = phoneAsOfUtc
        self.steps = steps
    }
}

/// What the watch read from its own HealthKit store for one local date. Held
/// in memory only: never written to the journal, sent to the phone or logged.
/// A value the watch could not read is nil, never 0.
public struct WatchHealth: Equatable {
    public let localDate: String
    public let asleepMinutes: Int?
    public let restingHrBpm: Int?
    public let hrvMs: Int?
    public let steps: Int?
    /// Nil when the watch has no phone count for today to measure against.
    public let stepsBaseline: StepsBaseline?

    public init(
        localDate: String, asleepMinutes: Int? = nil, restingHrBpm: Int? = nil, hrvMs: Int? = nil,
        steps: Int? = nil, stepsBaseline: StepsBaseline? = nil
    ) {
        self.localDate = localDate
        self.asleepMinutes = asleepMinutes
        self.restingHrBpm = restingHrBpm
        self.hrvMs = hrvMs
        self.steps = steps
        self.stepsBaseline = stepsBaseline
    }

    public var hasAnyValue: Bool {
        asleepMinutes != nil || restingHrBpm != nil || hrvMs != nil || steps != nil
    }
}

/// Today's four numbers after combining the phone's snapshot with what the
/// watch read (ADR-0012 decision 4, amendment 2026-11-27).
enum HealthMerge {
    struct Today: Equatable {
        var sleepMinutes: Int?
        var restingHr: Int?
        var hrv: Int?
        var steps: Int?
    }

    static func int(_ value: Any?) -> Int? { (value as? NSNumber).map { $0.intValue } }

    /// The phone's value wins for sleep, resting heart rate and HRV; the watch
    /// fills in what the phone did not send. Steps only grow during a day and
    /// each store may lack the other device's samples: with the watch's total
    /// at the phone's `as_of_utc` (the baseline) the watch's steps since then
    /// are added to the phone's count, `max(W, P + max(0, W - B))`; otherwise
    /// the larger of the two. [watch] must already be for today's local date.
    static func today(snapshot raw: [String: Any]?, watch: WatchHealth?) -> Today {
        let phoneSteps = int(raw?["steps"])
        let steps: Int?
        switch (phoneSteps, watch?.steps) {
        case (let p?, let w?):
            if let baseline = watch?.stepsBaseline, let asOf = raw?["as_of_utc"] as? String,
                baseline.phoneAsOfUtc == asOf
            {
                steps = max(w, p + max(0, w - baseline.steps))
            } else {
                steps = max(p, w)
            }
        case (let p?, nil): steps = p
        case (nil, let w): steps = w
        }
        return Today(
            sleepMinutes: int((raw?["sleep"] as? [String: Any])?["asleep_minutes"]) ?? watch?.asleepMinutes,
            restingHr: int(raw?["resting_hr_bpm"]) ?? watch?.restingHrBpm,
            hrv: int(raw?["hrv_ms"]) ?? watch?.hrvMs,
            steps: steps)
    }
}

/// A value of `WatchHealth` whose HealthKit query can fail.
public enum WatchHealthField: Hashable {
    case asleep, restingHr, hrv, steps
}

/// What the app keeps in memory between reads, with the account it was read
/// for. The watch is bound to one account at a time, so a sign out or a
/// rebind to another account must never show these values.
public struct HeldWatchHealth: Equatable {
    public let accountKey: String
    public let health: WatchHealth

    public init(accountKey: String, health: WatchHealth) {
        self.accountKey = accountKey
        self.health = health
    }

    /// The values while [boundKey] (the bound account, nil when unbound) is
    /// still the account they were read for; nil otherwise.
    public func ifCurrent(boundKey: String?) -> WatchHealth? {
        boundKey == accountKey ? health : nil
    }

    /// The held values after a new read. A field in [failed] (its query
    /// returned an error, not "no data") that the read left missing keeps the
    /// value held now, when that is for the same account and local date. The
    /// steps baseline goes with the steps value it was read with; a read
    /// without one (its query failed) keeps the held baseline when that was
    /// taken for [phoneAsOfUtc], the phone count this read measured against
    /// (nil: no phone count today). The merge ignores a baseline for another
    /// phone count anyway.
    public func updated(
        accountKey newKey: String, read: WatchHealth, failed: Set<WatchHealthField>, phoneAsOfUtc: String? = nil
    ) -> HeldWatchHealth {
        guard newKey == accountKey, read.localDate == health.localDate else {
            return HeldWatchHealth(accountKey: newKey, health: read)
        }
        let keepsBaseline = (read.steps == nil && failed.contains(.steps))
            || (phoneAsOfUtc != nil && health.stepsBaseline?.phoneAsOfUtc == phoneAsOfUtc)
        let merged = WatchHealth(
            localDate: read.localDate,
            asleepMinutes: read.asleepMinutes ?? (failed.contains(.asleep) ? health.asleepMinutes : nil),
            restingHrBpm: read.restingHrBpm ?? (failed.contains(.restingHr) ? health.restingHrBpm : nil),
            hrvMs: read.hrvMs ?? (failed.contains(.hrv) ? health.hrvMs : nil),
            steps: read.steps ?? (failed.contains(.steps) ? health.steps : nil),
            stepsBaseline: read.stepsBaseline ?? (keepsBaseline ? health.stepsBaseline : nil))
        return HeldWatchHealth(accountKey: newKey, health: merged)
    }
}


/// One local day's step total as HealthKit summed it; `start` is the day's
/// local midnight.
public struct DaySteps: Equatable {
    public let start: Date
    public let steps: Double

    public init(start: Date, steps: Double) {
        self.start = start
        self.steps = steps
    }
}

/// What the watch read from its own HealthKit store for the Sleep and Steps
/// detail screens (ADR-0012 decision 4, amendment 2026-12-14): the nights of
/// the 7 local days ending `localDate`, last night's stages and the steps of
/// the 6 days before. Memory only, like `WatchHealth`: never written to the
/// journal, `UserDefaults` or a file, never sent, logged or put in an `ack`.
/// A missing day is absent, never 0.
public struct WatchWeek: Equatable {
    public let localDate: String
    /// Asleep minutes per night, keyed by the local date the night ended on.
    public let asleepMinutes: [String: Int]
    /// Last night's (the night ending `localDate`) stage minutes; nil when it
    /// has no deep or REM sleep, like the phone's `hasStages`.
    public let stages: SleepStages?
    /// Steps per local date, for the 6 days before `localDate` only; today's
    /// count is the tile's merged value.
    public let steps: [String: Int]

    public init(localDate: String, asleepMinutes: [String: Int], stages: SleepStages?, steps: [String: Int]) {
        self.localDate = localDate
        self.asleepMinutes = asleepMinutes
        self.stages = stages
        self.steps = steps
    }
}

/// The week held in memory between reads, with the account it was read for.
public struct HeldWatchWeek: Equatable {
    public let accountKey: String
    public let week: WatchWeek

    public init(accountKey: String, week: WatchWeek) {
        self.accountKey = accountKey
        self.week = week
    }

    /// The week while [boundKey] is still the account it was read for.
    public func ifCurrent(boundKey: String?) -> WatchWeek? {
        boundKey == accountKey ? week : nil
    }

    /// Whether the app reads the week again: nothing is held for
    /// [accountKey] and today's local date, the app opened since the last
    /// read ([readAt] nil) or that read is [interval] old. Past days change
    /// rarely, so the 5-minute foreground refresh does not re-read them.
    public static func readIsDue(
        held: HeldWatchWeek?, accountKey: String, readAt: Date?, now: Date, timeZone: TimeZone,
        interval: TimeInterval = 15 * 60
    ) -> Bool {
        guard let held, let readAt, held.accountKey == accountKey,
            held.week.localDate == LocalDay.string(now, calendar: LocalDay.calendar(timeZone))
        else { return true }
        return now.timeIntervalSince(readAt) >= interval
    }

    /// The held week after a new read. When the sleep ([.asleep]) or steps
    /// query in [failed] returned an error, that part keeps what is held now
    /// for the same account and local date; anything else is the new read.
    public func updated(accountKey newKey: String, read: WatchWeek, failed: Set<WatchHealthField>) -> HeldWatchWeek {
        guard newKey == accountKey, read.localDate == week.localDate else {
            return HeldWatchWeek(accountKey: newKey, week: read)
        }
        let keepsSleep = failed.contains(.asleep)
        let keepsSteps = failed.contains(.steps)
        return HeldWatchWeek(
            accountKey: newKey,
            week: WatchWeek(
                localDate: read.localDate,
                asleepMinutes: keepsSleep ? week.asleepMinutes : read.asleepMinutes,
                stages: keepsSleep ? week.stages : read.stages,
                steps: keepsSteps ? week.steps : read.steps))
    }
}
