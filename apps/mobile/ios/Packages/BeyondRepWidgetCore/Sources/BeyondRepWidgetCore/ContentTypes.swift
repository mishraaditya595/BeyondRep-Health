import Foundation

// Pure widget content types (spec "Catalogue" and "States"). No SwiftUI, WidgetKit or UIKit types.
// Port of Kotlin WidgetContent.kt. `WidgetText` is the Kotlin `Text`; it is renamed so it can never
// shadow SwiftUI.Text inside the widget extension.

public enum WidgetKind: CaseIterable {
    case today, nextWorkout, energy, weekly, recovery, sleep, healthOverview, volume, streak, activity
    case heart, body, metric
    // Lock Screen accessory-only kinds.
    case train, steps, restingHR, hrv
}

public enum Metric: String, CaseIterable {
    case energy = "energy"
    case sleep = "sleep"
    case steps = "steps"
    case activeKcal = "active_kcal"
    case restingHR = "resting_hr"
    case hrv = "hrv"
    case weight = "weight"
    case volume = "volume"
    case streak = "streak"
    case workoutsWeek = "workouts_week"

    public static func fromKey(_ key: String?) -> Metric {
        guard let key, let metric = Metric(rawValue: key) else { return .energy }
        return metric
    }
}

public enum MetricColour {
    case training, energy, sleep, heart, activity, body, time, neutral, amber
    /// Recovery bar fatigue levels (light, moderate, heavy).
    case fatigueLight, fatigueModerate, fatigueHeavy
}

public enum HealthState { case notConnected, expired, stale, fresh }

/// Footer line: `update` "Open BeyondRep to update", `estimate` "Estimated recovery".
public enum Footer { case update, estimate }

public struct WidgetText: Equatable {
    public let res: TextRes
    public let args: [String]

    public init(res: TextRes, args: [String] = []) {
        self.res = res
        self.args = args
    }
}

func phrase(_ res: TextRes, _ args: String...) -> WidgetText { WidgetText(res: res, args: args) }
func valueText(_ v: String) -> WidgetText { phrase(.value, v) }

public enum Content<Body> {
    case noSnapshot
    case ready(body: Body, footer: Footer?, link: String)

    func map<U>(_ f: (Body) -> U) -> Content<U> {
        switch self {
        case .noSnapshot: return .noSnapshot
        case let .ready(body, footer, link): return .ready(body: f(body), footer: footer, link: link)
        }
    }
}

extension Content: Equatable where Body: Equatable {}

public struct ContentInputs {
    public let snapshot: Snapshot?
    public let now: Date
    public let zone: TimeZone
    public let locale: Locale

    public init(snapshot: Snapshot?, now: Date, zone: TimeZone, locale: Locale = .current) {
        self.snapshot = snapshot
        self.now = now
        self.zone = zone
        self.locale = locale
    }
}

/// One labelled value. `value` is formatted or `Format.missing`; `message` replaces it when set.
public struct Stat: Equatable {
    public var label: WidgetText
    public var value: String
    public var colour: MetricColour
    public var note: WidgetText?
    public var message: WidgetText?
    public var contentDescription: [WidgetText]
    /// Extra detail line, e.g. the weight's measured date; the stale "As of" stays in `note`.
    public var detail: WidgetText? = nil
    /// Small unit shown after the value ("bpm"); nil when the value carries its own.
    public var unit: WidgetText? = nil
}

public struct StatsBody: Equatable {
    public let stats: [Stat]
    public let contentDescription: [WidgetText]
}

public struct EnergyBody: Equatable {
    public let score: String
    /// The score as a number for the gauge; nil when no score is shown.
    public let scoreValue: Int?
    public let band: Band?
    public let bandText: WidgetText?
    public let colour: MetricColour
    public let tagColour: MetricColour
    public let asOf: String?
    public let learning: WidgetText?
    /// "As of <time>" when the health values are stale and a score is shown; else nil.
    public let staleNote: WidgetText?
    public let stale: Bool
    public let message: WidgetText?
    public let contentDescription: [WidgetText]
}

public struct NextWorkoutBody: Equatable {
    public let resume: Bool
    public let label: WidgetText
    public let title: String?
    public let program: String?
    public let position: WidgetText?
    public let counts: WidgetText?
    public let muscles: String?
    public let message: WidgetText?
    public let colour: MetricColour
    public let link: String
    public let contentDescription: [WidgetText]
}

/// `dots` (Sunday to Saturday counts) and `todayIndex` are nil when the week block is hidden.
public struct WeekBody: Equatable {
    public let dots: [Int]?
    public let todayIndex: Int?
    public let summary: WidgetText
    public let trainingTime: String
    public let colour: MetricColour
    public let contentDescription: [WidgetText]
}

public struct RecoveryRow: Equatable {
    public let group: String
    public let loadFraction: Float
    public let recovered: Bool
    /// The fatigue colour of a not yet recovered row; `.training` (unused) when recovered.
    public let colour: MetricColour
}

public struct RecoveryBody: Equatable {
    public let rows: [RecoveryRow]
    public let empty: WidgetText?
    public let colour: MetricColour
    public let contentDescription: [WidgetText]
}

public struct SleepBar: Equatable {
    public let label: WidgetText
    public let value: String
    public let minutes: Int?
}

public struct SleepBody: Equatable {
    public let asleep: String
    public let score: String
    public let bars: [SleepBar]
    public let colour: MetricColour
    public let note: WidgetText?
    public let message: WidgetText?
    public let contentDescription: [WidgetText]
}

public struct TodayBody: Equatable {
    public let session: NextWorkoutBody
    public let energy: EnergyBody
    public let sleep: Stat
    public let week: WeekBody
    /// Large size only: steps, resting HR.
    public let extras: [Stat]
    public let contentDescription: [WidgetText]
}

/// The body of any kind, for `WidgetContent.forKind`.
public enum KindBody: Equatable {
    case today(TodayBody)
    case nextWorkout(NextWorkoutBody)
    case energy(EnergyBody)
    case weekly(WeekBody)
    case recovery(RecoveryBody)
    case sleep(SleepBody)
    case stats(StatsBody)
}
