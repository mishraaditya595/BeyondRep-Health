import SwiftUI
import WidgetKit

#if canImport(BeyondRepWatchCore)
import BeyondRepWatchCore
#endif

/// Performance V2 metric colours, dark values (the watch is always dark).
enum ComplicationColors {
    static let energy = rgb(0x4EE6B0)
    static let sleep = rgb(0xC1A9FF)
    static let heart = rgb(0xFF6B6B)
    static let activity = rgb(0xFFA24A)
    static let training = rgb(0xD6FF60)
    static let amber = rgb(0xFFD18B)
    static let ink = rgb(0xF5F7F6)
    static let secondary = rgb(0xA5B0B8)

    static func tint(_ kind: WatchWidgetKind, lowBand: Bool) -> Color {
        switch kind {
        case .energy: return lowBand ? amber : energy
        case .sleep: return sleep
        case .restingHr, .hrv: return heart
        case .steps, .activeKcal: return activity
        case .nextWorkout, .train, .weekly, .recovery: return training
        }
    }

    private static func rgb(_ hex: UInt32) -> Color {
        Color(
            red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255)
    }
}

/// Names and symbols of the kinds (names from the shared watch string table).
enum ComplicationLook {
    static let appSymbol = "figure.strengthtraining.traditional"

    static func name(_ kind: WatchWidgetKind) -> String {
        switch kind {
        case .energy: return WatchWidgetStrings.english(.labelEnergy)
        case .nextWorkout: return WatchWidgetStrings.english(.labelNextWorkout)
        case .train: return WatchWidgetStrings.english(.train)
        case .weekly: return WatchWidgetStrings.english(.labelWeekly)
        case .sleep: return WatchWidgetStrings.english(.labelSleep)
        case .restingHr: return WatchWidgetStrings.english(.labelRestingHr)
        case .hrv: return WatchWidgetStrings.english(.labelHrv)
        case .steps: return WatchWidgetStrings.english(.labelSteps)
        case .activeKcal: return WatchWidgetStrings.english(.labelActiveKcal)
        case .recovery: return WatchWidgetStrings.english(.labelRecovery)
        }
    }

    static func symbol(_ kind: WatchWidgetKind) -> String {
        switch kind {
        case .energy: return "bolt.fill"
        case .nextWorkout, .train: return "dumbbell.fill"
        case .weekly: return "calendar"
        case .sleep: return "bed.double.fill"
        case .restingHr: return "heart.fill"
        case .hrv: return "waveform.path.ecg"
        case .steps: return "figure.walk"
        case .activeKcal: return "flame.fill"
        case .recovery: return "figure.cooldown"
        }
    }
}

/// Every family of every kind, rendering `ComplicationContent`. Health kinds are privacy
/// sensitive: the system redacts their text on a locked watch, and since redaction keeps colours
/// and shapes, the health tint goes neutral and gauges are not drawn while redacted. Training
/// values stay visible. A tap opens `content.link` and never starts a workout.
struct ComplicationView: View {
    let entry: ComplicationEntry
    @Environment(\.widgetFamily) private var family
    @Environment(\.redactionReasons) private var redaction

    private var content: ComplicationContent { entry.content }
    private var health: Bool { WatchWidgetContent.isHealth(entry.kind) }
    private var hideHealth: Bool { health && redaction.contains(.privacy) }
    private var kindColour: Color {
        hideHealth ? ComplicationColors.secondary : ComplicationColors.tint(entry.kind, lowBand: entry.lowBand)
    }
    /// Train shows the dumbbell until a workout runs, then "Resume".
    private var trainSymbolOnly: Bool { entry.kind == .train && content.link != .workout }

    var body: some View {
        spoken(
            Group {
                if content.state == .openApp {
                    openApp
                } else {
                    switch family {
                    case .accessoryRectangular: rectangular
                    case .accessoryInline: Text(content.long)
                    case .accessoryCorner: corner
                    default: circular
                    }
                }
            }
            .privacySensitive(health)
        )
        .widgetURL(content.link.url)
        .containerBackground(for: .widget) { Color.clear }
    }

    /// The description holds the value ("Resting 52 bpm") and `.privacySensitive()` does not mask
    /// a custom label, so while health is hidden the combined, redacted children speak instead
    /// (as `WidgetChrome.spoken` on the phone).
    @ViewBuilder private func spoken<Inner: View>(_ inner: Inner) -> some View {
        if hideHealth {
            inner.accessibilityElement(children: .combine)
        } else {
            inner.accessibilityElement(children: .ignore).accessibilityLabel(content.description)
        }
    }

    // MARK: - Open app (no file, not signed in)

    @ViewBuilder private var openApp: some View {
        switch family {
        case .accessoryInline:
            Text(content.long)
        case .accessoryRectangular:
            HStack(spacing: 6) {
                Image(systemName: ComplicationLook.appSymbol).foregroundStyle(ComplicationColors.training)
                Text(content.long).font(.headline).lineLimit(2).minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        case .accessoryCorner:
            Image(systemName: ComplicationLook.appSymbol)
                .font(.title3)
                .widgetAccentable()
                .widgetLabel(content.long)
        default:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: ComplicationLook.appSymbol).font(.title3).widgetAccentable()
            }
        }
    }

    // MARK: - Circular

    @ViewBuilder private var circular: some View {
        if let gauge = content.gauge, !hideHealth {
            gaugeView(gauge)
        } else {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    if trainSymbolOnly || entry.kind == .nextWorkout {
                        Image(systemName: ComplicationLook.symbol(entry.kind))
                            .font(trainSymbolOnly ? .title3 : .caption)
                            .foregroundStyle(kindColour)
                            .widgetAccentable()
                    }
                    if !trainSymbolOnly {
                        Text(content.short)
                            .font(.system(.body, design: .rounded).weight(.semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.4)
                            .widgetAccentable()
                    }
                }
                .padding(4)
            }
        }
    }

    @ViewBuilder private func gaugeView(_ gauge: ComplicationContent.Gauge) -> some View {
        let upper = Double(max(gauge.max, 1))
        let value = min(max(Double(gauge.value), 0), upper)
        if entry.kind == .energy {
            Gauge(value: value, in: 0...upper) {
                Text(ComplicationLook.name(entry.kind))
            } currentValueLabel: {
                Text(content.short).widgetAccentable()
            }
            .gaugeStyle(.accessoryCircular)
            .tint(kindColour)
        } else {
            Gauge(value: value, in: 0...upper) {
                Text(ComplicationLook.name(entry.kind))
            } currentValueLabel: {
                Text(content.short).minimumScaleFactor(0.5).widgetAccentable()
            }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(kindColour)
        }
    }

    // MARK: - Rectangular (also the Smart Stack)

    @ViewBuilder private var rectangular: some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(ComplicationLook.name(entry.kind))
                .font(.caption2.weight(.semibold))
                .foregroundStyle(kindColour)
                .widgetAccentable()
            if !content.groups.isEmpty {
                recoveryRows
            } else if !content.dots.isEmpty {
                weekDots
                Text(content.long).font(.footnote).lineLimit(1).minimumScaleFactor(0.6)
            } else if let first = content.lines.first {
                Text(first)
                    .font(.headline)
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                    .widgetAccentable()
                ForEach(Array(content.lines.dropFirst().prefix(2).enumerated()), id: \.offset) { _, line in
                    Text(line)
                        .font(.footnote)
                        .foregroundStyle(ComplicationColors.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            } else {
                Text(content.long).font(.headline).lineLimit(2).minimumScaleFactor(0.6)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Weekly: one dot per day of this week, filled on days with a workout.
    private var weekDots: some View {
        HStack(spacing: 4) {
            ForEach(Array(content.dots.enumerated()), id: \.offset) { _, count in
                Circle()
                    .fill(count > 0 ? kindColour : ComplicationColors.secondary.opacity(0.35))
                    .frame(width: 8, height: 8)
            }
        }
        .widgetAccentable()
    }

    /// Recovery: up to 3 groups with load bars, then "Estimated recovery".
    private var recoveryRows: some View {
        VStack(alignment: .leading, spacing: 1) {
            ForEach(Array(content.groups.enumerated()), id: \.offset) { _, group in
                HStack(spacing: 4) {
                    Text(group.group).font(.footnote).lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 2)
                    ZStack(alignment: .leading) {
                        Capsule().fill(ComplicationColors.secondary.opacity(0.35)).frame(width: 40, height: 4)
                        Capsule()
                            .fill(kindColour)
                            .frame(width: 40 * min(max(Double(group.loadMilli) / 1000, 0), 1), height: 4)
                            .widgetAccentable()
                    }
                }
            }
            if let note = content.lines.last {
                Text(note).font(.caption2).foregroundStyle(ComplicationColors.secondary).lineLimit(1)
            }
        }
    }

    // MARK: - Corner

    @ViewBuilder private var corner: some View {
        let main = cornerMain
        if let gauge = content.gauge, !hideHealth {
            let upper = Double(max(gauge.max, 1))
            main.widgetLabel {
                Gauge(value: min(max(Double(gauge.value), 0), upper), in: 0...upper) {
                    Text(ComplicationLook.name(entry.kind))
                }
                .tint(kindColour)
            }
        } else {
            main.widgetLabel(entry.kind == .train ? content.long : ComplicationLook.name(entry.kind))
        }
    }

    @ViewBuilder private var cornerMain: some View {
        if trainSymbolOnly {
            Image(systemName: ComplicationLook.symbol(entry.kind))
                .font(.title3)
                .foregroundStyle(kindColour)
                .widgetAccentable()
        } else {
            Text(content.short)
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.4)
                .foregroundStyle(kindColour)
                .widgetAccentable()
        }
    }
}
