import SwiftUI
#if canImport(BeyondRepWatchCore)
import BeyondRepWatchCore
#endif

/// Performance V2 dark tokens and the metric colours (docs/DESIGN_SYSTEM.md,
/// "Metric colours"; dark values only). The metric values come from
/// `MetricColor` in BeyondRepWatchCore so they are tested once.
enum Palette {
    static let canvas = Color(red: 0x17 / 255, green: 0x15 / 255, blue: 0x13 / 255)
    static let surface = Color(red: 0x23 / 255, green: 0x21 / 255, blue: 0x1F / 255)
    static let ink = Color(red: 0xF5 / 255, green: 0xF3 / 255, blue: 0xF0 / 255)
    static let secondary = Color(red: 0xB5 / 255, green: 0xAA / 255, blue: 0x9F / 255)
    static let performance = Color(red: 0xE4 / 255, green: 0x91 / 255, blue: 0x60 / 255)
    static let caution = Color(red: 0xFF / 255, green: 0xD1 / 255, blue: 0x8B / 255)
    static let destructive = Color(red: 0xFF / 255, green: 0x85 / 255, blue: 0x87 / 255)

    static let accentSoft = Color(rgb: 0x382C25)
    static let cautionSoft = Color(rgb: 0x473625)

    static let training = metric(.training)
    static let time = metric(.time)
    static let distance = metric(.distance)
    static let heart = metric(.heart)
    static let energy = metric(.energy)
    static let sleep = metric(.sleep)
    static let activity = metric(.activity)
    static let body = metric(.body)

    /// The colour of a recovery bar by fatigue level.
    static func fatigue(_ l: FatigueLevel) -> Color { Color(rgb: l.rgb) }

    static func metric(_ c: MetricColor) -> Color { Color(rgb: c.rgb) }

    /// The colour a status line is drawn in.
    static func tone(_ tone: Tone) -> Color {
        switch tone {
        case .good: return performance
        case .neutral: return secondary
        case .caution: return caution
        }
    }

    /// The accent of a metric's tile and detail screen.
    static func accent(_ m: Metric) -> Color { metric(m.color) }

    static func stage(_ s: SleepStageShade) -> Color { Color(rgb: s.rgb) }

    /// The colour of the energy band word.
    static func band(_ b: EnergyBand) -> Color { b.isWarning ? caution : secondary }
}

private extension Color {
    init(rgb: UInt32) {
        self.init(
            red: Double((rgb >> 16) & 0xFF) / 255,
            green: Double((rgb >> 8) & 0xFF) / 255,
            blue: Double(rgb & 0xFF) / 255)
    }
}
