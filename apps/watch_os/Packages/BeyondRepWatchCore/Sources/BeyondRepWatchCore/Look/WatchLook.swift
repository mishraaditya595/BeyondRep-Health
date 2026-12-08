import Foundation

/// The metric colours, dark values only. Source of the values:
/// `docs/DESIGN_SYSTEM.md`, "Metric colours". `heart` is its own token and is
/// not the destructive red (`0xFF8587`).
public enum MetricColor: CaseIterable, Equatable {
    case training, time, distance, heart, energy, sleep, activity, body

    public var rgb: UInt32 {
        switch self {
        case .training: return 0xE49160
        case .time: return 0xFFD54A
        case .distance: return 0x5CC8FF
        case .heart: return 0xFF6B6B
        case .energy: return 0x4EE6B0
        case .sleep: return 0xC1A9FF
        case .activity: return 0x9BD27E
        case .body: return 0xFF8AC2
        }
    }

    /// This colour for a shown value; nil for a missing one ("—" or nil),
    /// which is never coloured.
    public func forValue(_ value: String?) -> MetricColor? {
        guard let value, value != GlanceState.missing else { return nil }
        return self
    }
}

extension Metric {
    public var color: MetricColor {
        switch self {
        case .sleep: return .sleep
        case .restingHr, .hrv: return .heart
        case .steps: return .activity
        }
    }
}

/// Sleep stage colours (dark): shades of the sleep colour.
public enum SleepStageShade: CaseIterable {
    case deep, core, rem, awake

    public var rgb: UInt32 {
        switch self {
        case .deep: return 0x5B48A8
        case .core: return 0x8E7AE0
        case .rem: return 0xC1A9FF
        case .awake: return 0xB5AA9F
        }
    }
}

/// How tired a muscle group is, from its load on the wire. Dark values only.
/// A recovered group has no level.
public enum FatigueLevel: CaseIterable, Equatable {
    case light, moderate, heavy

    public var rgb: UInt32 {
        switch self {
        case .light: return 0xE8C8A0
        case .moderate: return 0xE49160
        case .heavy: return 0xDF5A42
        }
    }

    /// The level word for VoiceOver, lower case.
    public var spoken: String {
        switch self {
        case .light: return "light fatigue"
        case .moderate: return "moderate fatigue"
        case .heavy: return "heavy fatigue"
        }
    }

    /// nil when recovered; light below 400, moderate below 700, else heavy
    /// (a boundary goes to the higher level).
    public static func of(loadMilli: Int, recovered: Bool) -> FatigueLevel? {
        if recovered { return nil }
        if loadMilli < 400 { return .light }
        if loadMilli < 700 { return .moderate }
        return .heavy
    }
}

/// The four words asked after a set. The RPE sent is unchanged.
public enum EffortChoice: CaseIterable, Equatable {
    case easy, good, hard, max

    public var word: String {
        switch self {
        case .easy: return "Easy"
        case .good: return "Good"
        case .hard: return "Hard"
        case .max: return "Max"
        }
    }

    public var hint: String {
        switch self {
        case .easy: return "4+ left"
        case .good: return "2-3 left"
        case .hard: return "1 left"
        case .max: return "0 left"
        }
    }

    /// For VoiceOver, e.g. "Hard, 1 rep left".
    public var spoken: String {
        switch self {
        case .easy: return "Easy, 4 or more reps left"
        case .good: return "Good, 2 to 3 reps left"
        case .hard: return "Hard, 1 rep left"
        case .max: return "Max, 0 reps left"
        }
    }

    public var rpe: Double {
        switch self {
        case .easy: return 6
        case .good: return 7.5
        case .hard: return 9
        case .max: return 10
        }
    }
}

/// The energy band as the phone sends it on the wire. An unknown wire string
/// has no band and no word.
public enum EnergyBand: String {
    case good, fair, low

    public var word: String {
        switch self {
        case .good: return "Good"
        case .fair: return "Fair"
        case .low: return "Low"
        }
    }

    public var isWarning: Bool { self == .low }
}

extension ReadinessLine {
    public var energyBand: EnergyBand? { EnergyBand(rawValue: band) }
}

/// One labelled summary statistic; `spoken` is the full VoiceOver text.
public struct StatLine: Equatable {
    public let label: String
    public let value: String
    public let unit: String?
    public let color: MetricColor?
    public let spoken: String

    public init(label: String, value: String, unit: String?, color: MetricColor?, spoken: String) {
        self.label = label
        self.value = value
        self.unit = unit
        self.color = color
        self.spoken = spoken
    }
}

public enum WatchLook {
    /// "Chest, recovered" or "Chest, heavy fatigue, 70 percent load".
    public static func recoverySpoken(group: String, loadMilli: Int, recovered: Bool) -> String {
        guard let level = FatigueLevel.of(loadMilli: loadMilli, recovered: recovered) else {
            return "\(group), recovered"
        }
        return "\(group), \(level.spoken), \(min(100, max(0, loadMilli / 10))) percent load"
    }

    /// `m:ss`, or `h:mm:ss` from an hour on; a negative time reads "0:00".
    public static func clock(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let hours = total / 3600
        let minutes = (total % 3600) / 60
        let secs = total % 60
        return hours > 0 ? String(format: "%d:%02d:%02d", hours, minutes, secs) : String(format: "%d:%02d", minutes, secs)
    }

    /// Time, Sets, then Average heart rate only when it is known.
    public static func summaryLines(elapsed: TimeInterval, sets: Int, averageHeartRate: Int?) -> [StatLine] {
        let time = clock(elapsed)
        var lines = [
            StatLine(label: "Time", value: time, unit: nil, color: .time, spoken: "Time \(time)"),
            StatLine(label: "Sets", value: String(sets), unit: nil, color: nil, spoken: "Sets \(sets)"),
        ]
        if let averageHeartRate {
            lines.append(StatLine(
                label: "Average heart rate", value: String(averageHeartRate), unit: "bpm", color: .heart,
                spoken: "Average heart rate \(averageHeartRate) beats per minute"))
        }
        return lines
    }
}
