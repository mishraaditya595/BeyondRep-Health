import SwiftUI
#if canImport(BeyondRepWatchCore)
import BeyondRepWatchCore
#endif

enum MetricTextSize { case large, medium, small }

/// A measured value with its unit. A missing value ("—" or nil) is drawn in
/// secondary with no unit and is never coloured.
struct MetricValueText: View {
    let value: String?
    let unit: String?
    let color: MetricColor?
    var size: MetricTextSize = .medium

    private var isMissing: Bool { value == nil || value == GlanceState.missing }

    private var valueFont: Font {
        switch size {
        case .large: return .system(.title2, design: .rounded).bold()
        case .medium: return .system(.title3, design: .rounded).bold()
        case .small: return .footnote.weight(.semibold)
        }
    }

    private var unitFont: Font {
        switch size {
        case .large: return .footnote.bold()
        case .medium: return .caption2.bold()
        case .small: return .caption2.weight(.semibold)
        }
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(isMissing ? GlanceState.missing : (value ?? ""))
                .font(valueFont.monospacedDigit())
                .foregroundStyle(isMissing ? Palette.secondary : (color.map(Palette.metric) ?? Palette.ink))
            if !isMissing, let unit {
                Text(unit)
                    .font(unitFont.monospacedDigit())
                    .foregroundStyle(color.map(Palette.metric) ?? Palette.ink)
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
    }
}

extension Text {
    /// The one title style: ink, semibold.
    func watchTitle() -> Text {
        font(.footnote.weight(.semibold)).foregroundStyle(Palette.ink)
    }
}

/// A pill: copper on `accentSoft`, or caution on `cautionSoft` for a warning.
struct WatchTag: View {
    let text: String
    var warning = false

    var body: some View {
        Text(text)
            .font(.caption2.weight(.heavy))
            .foregroundStyle(warning ? Palette.caution : Palette.performance)
            .padding(.horizontal, 8)
            .padding(.vertical, 2)
            .background(Capsule().fill(warning ? Palette.cautionSoft : Palette.accentSoft))
            .accessibilityHidden(true)
    }
}

/// The energy band word: a warning tag for low, a quiet word for good and
/// fair, nothing for an unknown band.
struct EnergyBandMark: View {
    let band: String

    var body: some View {
        if let b = EnergyBand(rawValue: band) {
            Group {
                if b.isWarning {
                    WatchTag(text: b.word, warning: true)
                } else {
                    Text(b.word)
                        .font(.caption2)
                        .foregroundStyle(Palette.band(b))
                }
            }
            .accessibilityHidden(true)
        } else {
            EmptyView()
        }
    }
}

extension View {
    /// The copper filled button; disabled, it is a muted surface fill with secondary text (as on Wear OS).
    func primaryAction(enabled: Bool = true) -> some View {
        buttonStyle(.borderedProminent)
            .tint(enabled ? Palette.performance : Palette.surface)
            .foregroundStyle(enabled ? Palette.canvas : Palette.secondary)
    }
}
