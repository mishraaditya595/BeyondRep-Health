import SwiftUI
import UIKit

/// Performance V2 colours (docs/DESIGN_SYSTEM.md) as dark/light pairs, the same tokens as the
/// Android widgets (WidgetColors in Theme.kt). Fixed brand colours: the metric colours carry meaning.
enum WidgetColors {
    /// `dark` and `light` are 0xAARRGGBB.
    private static func pair(_ dark: UInt32, _ light: UInt32) -> Color {
        Color(uiColor: UIColor { trait in
            trait.userInterfaceStyle == .dark ? WidgetColors.uiColor(dark) : WidgetColors.uiColor(light)
        })
    }

    private static func uiColor(_ argb: UInt32) -> UIColor {
        UIColor(
            red: CGFloat((argb >> 16) & 0xFF) / 255,
            green: CGFloat((argb >> 8) & 0xFF) / 255,
            blue: CGFloat(argb & 0xFF) / 255,
            alpha: CGFloat((argb >> 24) & 0xFF) / 255
        )
    }

    static let surface = pair(0xFF23211F, 0xFFFFFFFF)
    static let ink = pair(0xFFF5F3F0, 0xFF2A1F18)
    static let inkSecondary = pair(0xFFB5AA9F, 0xFF6F5F54)

    /// Unfilled week dots and bar tracks: secondary ink at low alpha.
    static let track = pair(0x40B5AA9F, 0x406F5F54)

    private static let training = pair(0xFFE49160, 0xFFA05228)
    private static let energy = pair(0xFF4EE6B0, 0xFF0A7A58)
    private static let sleep = pair(0xFFC1A9FF, 0xFF6650AB)
    private static let heart = pair(0xFFFF6B6B, 0xFFC0282D)
    private static let activity = pair(0xFF9BD27E, 0xFF3F7A22)
    private static let body = pair(0xFFFF8AC2, 0xFFA8327A)
    private static let time = pair(0xFFFFD54A, 0xFF8A6400)

    /// Caution tag (energy Low band): amber, never a red number.
    private static let amber = pair(0xFFFFD18B, 0xFF896123)

    /// Recovery fatigue levels (light, moderate, heavy), the same hues as the app's muscle map.
    private static let fatigueLight = pair(0xFFE8C8A0, 0xFFE3BE8E)
    private static let fatigueModerate = pair(0xFFE49160, 0xFFC0763F)
    private static let fatigueHeavy = pair(0xFFDF5A42, 0xFFA3361F)

    static func of(_ colour: MetricColour) -> Color {
        switch colour {
        case .training: return training
        case .energy: return energy
        case .sleep: return sleep
        case .heart: return heart
        case .activity: return activity
        case .body: return body
        case .time: return time
        case .neutral: return ink
        case .amber: return amber
        case .fatigueLight: return fatigueLight
        case .fatigueModerate: return fatigueModerate
        case .fatigueHeavy: return fatigueHeavy
        }
    }
}

/// Text styles, so the widgets follow Dynamic Type; values also shrink to fit (`minimumScaleFactor`).
enum WidgetFonts {
    static let label = Font.caption.weight(.medium)
    static let secondary = Font.caption2
    static let message = Font.footnote
    static let title = Font.headline
    static let tag = Font.caption.weight(.bold)
    static let unit = Font.caption.weight(.medium)

    /// Big number sizes: hero (small widgets), large, medium, small (grids and pairs).
    enum Value {
        case hero, large, medium, small

        var font: Font {
            switch self {
            case .hero: return Font.system(.largeTitle, design: .rounded).weight(.bold)
            case .large: return Font.system(.title, design: .rounded).weight(.bold)
            case .medium: return Font.system(.title2, design: .rounded).weight(.bold)
            case .small: return Font.system(.title3, design: .rounded).weight(.bold)
            }
        }
    }
}
