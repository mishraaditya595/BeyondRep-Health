import SwiftUI
import WidgetKit

// Shared widget building blocks, ported from the Android Glance Components.kt. The content rules
// live in BeyondRepWidgetCore (compiled into this module); views only lay them out.

/// Resolved English and spoken forms (WidgetUi in Strings.kt).
enum WidgetUI {
    static func text(_ t: WidgetText) -> String { WidgetStrings.english(t) }

    /// One VoiceOver label: the parts joined with ", " ("Energy, 72, Good, As of 8:42 AM").
    static func describe(_ parts: [WidgetText]) -> String { parts.map { text($0) }.joined(separator: ", ") }

    /// "Sleep 7h 15m": a label and its value.
    static func labelled(_ label: WidgetText, _ value: String) -> String {
        text(WidgetText(res: .labelledValue, args: [text(label), value]))
    }

    /// Details on one line ("Sample Program · 2 of 4"); nil when there are none.
    static func joined(_ parts: [String]) -> String? {
        guard var out = parts.first else { return nil }
        for part in parts.dropFirst() { out = text(WidgetText(res: .joined, args: [out, part])) }
        return out
    }

    static func footer(_ footer: Footer) -> WidgetText {
        switch footer {
        case .update: return WidgetText(res: .openToUpdate)
        case .estimate: return WidgetText(res: .estimatedRecovery)
        }
    }

    /// The tap target of any content: its link, or the set-up link without a snapshot.
    static func link<Value>(_ content: Content<Value>) -> String {
        switch content {
        case .noSnapshot: return WidgetContent.noSnapshotLink
        case let .ready(_, _, link): return link
        }
    }
}

/// A body with a spoken description.
protocol Described {
    var contentDescription: [WidgetText] { get }
}

extension TodayBody: Described {}
extension NextWorkoutBody: Described {}
extension EnergyBody: Described {}
extension WeekBody: Described {}
extension RecoveryBody: Described {}
extension SleepBody: Described {}
extension StatsBody: Described {}

extension DynamicTypeSize {
    /// Largest text sizes: layouts drop secondary lines rather than clip (Android fontScale >= 1.3).
    var dropsSecondaryLines: Bool { self >= .xxxLarge }
}

/// The root of every widget: the tap link for the whole widget, one combined VoiceOver label and
/// the container background (the surface colour on the home screen, clear on the Lock Screen).
struct WidgetChrome<Inner: View>: View {
    let link: String
    let label: String
    let background: Color
    let inner: Inner
    @Environment(\.redactionReasons) private var redaction

    init(link: String, label: String, background: Color = WidgetColors.surface, @ViewBuilder inner: () -> Inner) {
        self.link = link
        self.label = label
        self.background = background
        self.inner = inner()
    }

    var body: some View {
        spoken
            .widgetURL(URL(string: link))
            .containerBackground(background, for: .widget)
    }

    /// While values are redacted (locked device), the spoken label must not reveal them: the combined
    /// children speak instead, and the privacy-sensitive ones stay redacted.
    @ViewBuilder private var spoken: some View {
        if redaction.contains(.privacy) {
            inner.accessibilityElement(children: .combine)
        } else {
            inner.accessibilityElement(children: .combine).accessibilityLabel(label)
        }
    }
}

/// A home screen card: the no-snapshot state, or `inner` above the footer line.
struct CardView<Value: Described, Inner: View>: View {
    let content: Content<Value>
    let inner: (Value) -> Inner

    init(_ content: Content<Value>, @ViewBuilder inner: @escaping (Value) -> Inner) {
        self.content = content
        self.inner = inner
    }

    var body: some View {
        switch content {
        case .noSnapshot:
            NoSnapshotView()
        case let .ready(value, footer, link):
            let footerText = footer.map { WidgetUI.footer($0) }
            let spoken = value.contentDescription + (footerText.map { [$0] } ?? [])
            WidgetChrome(link: link, label: WidgetUI.describe(spoken)) {
                VStack(alignment: .leading, spacing: 2) {
                    inner(value)
                    Spacer(minLength: 0)
                    if let footerText = footerText {
                        SecondaryLine(WidgetUI.text(footerText))
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }
}

/// "Open BeyondRep to set up" for every family; a tap opens the app, whose sign-in gate takes over.
struct NoSnapshotView: View {
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let message = WidgetUI.text(WidgetContent.noSnapshotText)
        switch family {
        case .accessoryInline:
            WidgetChrome(link: WidgetContent.noSnapshotLink, label: message, background: .clear) {
                Text(message)
            }
        case .accessoryCircular:
            WidgetChrome(link: WidgetContent.noSnapshotLink, label: message, background: .clear) {
                ZStack {
                    AccessoryWidgetBackground()
                    Text(Format.missing).font(WidgetFonts.title)
                }
            }
        case .accessoryRectangular:
            WidgetChrome(link: WidgetContent.noSnapshotLink, label: message, background: .clear) {
                Text(message).font(WidgetFonts.message).lineLimit(3).frame(maxWidth: .infinity, alignment: .leading)
            }
        default:
            WidgetChrome(link: WidgetContent.noSnapshotLink, label: message) {
                VStack(alignment: .leading, spacing: 6) {
                    CardTitle("BeyondRep")
                    StateMessage(message)
                    Spacer(minLength: 0)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }
}

/// A sentence in place of values ("Connect health in BeyondRep").
struct StateMessage: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(WidgetFonts.message)
            .foregroundStyle(WidgetColors.inkSecondary)
            .lineLimit(3)
            .minimumScaleFactor(0.8)
    }
}

/// Small label above a value, in secondary ink.
struct CardLabel: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(WidgetFonts.label)
            .foregroundStyle(WidgetColors.inkSecondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
    }
}

/// Title in ink (workout names).
struct CardTitle: View {
    let text: String
    init(_ text: String) { self.text = text }

    var body: some View {
        Text(text)
            .font(WidgetFonts.title)
            .foregroundStyle(WidgetColors.ink)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
    }
}

/// Secondary line ("As of 8:42 AM", counts, dates). `droppable` lines disappear at the largest text
/// sizes; `sensitive` lines (a health value) are redacted on a locked device.
struct SecondaryLine: View {
    let text: String
    let droppable: Bool
    let sensitive: Bool
    @Environment(\.dynamicTypeSize) private var typeSize

    init(_ text: String, droppable: Bool = false, sensitive: Bool = false) {
        self.text = text
        self.droppable = droppable
        self.sensitive = sensitive
    }

    var body: some View {
        if !(droppable && typeSize.dropsSecondaryLines) {
            Text(text)
                .font(WidgetFonts.secondary)
                .foregroundStyle(WidgetColors.inkSecondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .privacySensitive(sensitive)
        }
    }
}

/// Coloured tag word, e.g. the energy band (amber for Low). A sensitive tag turns neutral while
/// values are redacted: redaction keeps the colour, and amber alone would reveal the Low band.
struct TagText: View {
    let text: String
    let colour: MetricColour
    let sensitive: Bool
    @Environment(\.redactionReasons) private var redaction

    init(_ text: String, colour: MetricColour, sensitive: Bool) {
        self.text = text
        self.colour = colour
        self.sensitive = sensitive
    }

    var body: some View {
        Text(text)
            .font(WidgetFonts.tag)
            .foregroundStyle(
                sensitive && redaction.contains(.privacy) ? WidgetColors.inkSecondary : WidgetColors.of(colour)
            )
            .lineLimit(1)
            .privacySensitive(sensitive)
    }
}

/// Big number with a small unit ("8,400" + "kg"). A missing value is "—" in secondary ink, never a
/// metric colour. `sensitive` (health and energy values) redacts it on a locked device.
struct MetricValue: View {
    let value: String
    let colour: MetricColour
    let size: WidgetFonts.Value
    let unit: String?
    let sensitive: Bool

    init(_ value: String, colour: MetricColour, size: WidgetFonts.Value = .hero, unit: String? = nil, sensitive: Bool) {
        self.value = value
        self.colour = colour
        self.size = size
        self.unit = unit
        self.sensitive = sensitive
    }

    var body: some View {
        let parts = split()
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(parts.number)
                .font(size.font)
                .widgetAccentable()
            if let unitText = parts.unit {
                Text(unitText).font(WidgetFonts.unit)
            }
        }
        .foregroundStyle(value == Format.missing ? WidgetColors.inkSecondary : WidgetColors.of(colour))
        .lineLimit(1)
        .minimumScaleFactor(0.5)
        .privacySensitive(sensitive)
    }

    /// The explicit unit, or a trailing letters-only word of the value ("8,400 kg"); "1h 30m" stays whole.
    private func split() -> (number: String, unit: String?) {
        if value == Format.missing { return (value, nil) }
        if let unit = unit { return (value, unit) }
        if let space = value.lastIndex(of: " ") {
            let tail = String(value[value.index(after: space)...])
            if !tail.isEmpty && tail.allSatisfy({ $0.isLetter }) {
                return (String(value[..<space]), tail)
            }
        }
        return (value, nil)
    }
}

/// Label, value (or message), then the detail and the stale "As of" note unless the text is very large.
struct StatBlock: View {
    let stat: Stat
    let size: WidgetFonts.Value
    let sensitive: Bool

    init(_ stat: Stat, size: WidgetFonts.Value = .hero, sensitive: Bool) {
        self.stat = stat
        self.size = size
        self.sensitive = sensitive
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            CardLabel(WidgetUI.text(stat.label))
            if let message = stat.message {
                StateMessage(WidgetUI.text(message))
            } else {
                MetricValue(
                    stat.value, colour: stat.colour, size: size, unit: stat.unit.map { WidgetUI.text($0) },
                    sensitive: sensitive
                )
                if let detail = stat.detail {
                    SecondaryLine(WidgetUI.text(detail), droppable: true, sensitive: sensitive)
                }
                if let note = stat.note {
                    SecondaryLine(WidgetUI.text(note), droppable: true)
                }
            }
        }
    }
}

/// The one message every stat shares ("Connect health in BeyondRep"), shown once; else nil.
func sharedMessage(_ stats: StatsBody) -> WidgetText? {
    guard let first = stats.stats.first?.message else { return nil }
    return stats.stats.allSatisfy { $0.message == first } ? first : nil
}

/// Two stats stacked in a small card (Activity, Heart): value then label, one stale note at the end.
struct PairedStats: View {
    let stats: StatsBody
    let sensitive: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let shared = sharedMessage(stats) {
                StateMessage(WidgetUI.text(shared))
            } else {
                ForEach(stats.stats.indices, id: \.self) { index in
                    let stat = stats.stats[index]
                    if let message = stat.message {
                        StateMessage(WidgetUI.text(message))
                    } else {
                        MetricValue(
                            stat.value, colour: stat.colour, size: .medium, unit: stat.unit.map { WidgetUI.text($0) },
                            sensitive: sensitive
                        )
                    }
                    SecondaryLine(WidgetUI.text(stat.label))
                }
                if let note = stats.stats.compactMap({ $0.note }).first {
                    SecondaryLine(WidgetUI.text(note), droppable: true)
                }
            }
        }
    }
}

/// Seven Sunday-to-Saturday dots, filled in the training colour on days with a workout.
struct WeekDots: View {
    let dots: [Int]
    let colour: MetricColour

    var body: some View {
        HStack(spacing: 6) {
            ForEach(dots.indices, id: \.self) { index in
                Circle()
                    .fill(dots[index] > 0 ? WidgetColors.of(colour) : WidgetColors.track)
                    .frame(width: 12, height: 12)
            }
        }
        .accessibilityHidden(true)
    }
}

/// Horizontal bar, `fraction` 0...1 filled.
struct LoadBar: View {
    let fraction: Float
    let colour: MetricColour
    var width: CGFloat = 56

    var body: some View {
        let filled = CGFloat(min(max(fraction, 0), 1))
        ZStack(alignment: .leading) {
            Capsule().fill(WidgetColors.track).frame(width: width, height: 6)
            Capsule().fill(WidgetColors.of(colour)).frame(width: width * filled, height: 6)
        }
        .accessibilityHidden(true)
    }
}

/// A part of a medium or large widget with its own tap target (Resume versus the rest of Today).
struct LinkArea<Inner: View>: View {
    let link: String
    let inner: Inner

    init(link: String, @ViewBuilder inner: () -> Inner) {
        self.link = link
        self.inner = inner()
    }

    var body: some View {
        if let url = URL(string: link) {
            Link(destination: url) { inner }
        } else {
            inner
        }
    }
}

/// Lock Screen inline family: the one-line text from `WidgetContent.inline`. Health lines are
/// redacted on a locked device.
struct InlineLine: View {
    let kind: WidgetKind
    let inputs: ContentInputs
    let sensitive: Bool

    var body: some View {
        let line = WidgetContent.inline(kind, inputs).map { WidgetUI.text($0) } ?? Format.missing
        WidgetChrome(link: WidgetUI.link(WidgetContent.forKind(kind, inputs)), label: line, background: .clear) {
            Text(line).privacySensitive(sensitive)
        }
    }
}

/// Lock Screen circular family showing one value with a symbol above it and a unit below.
struct CircularValue: View {
    let symbol: String
    let value: String
    let unit: String?
    let link: String
    let label: String
    let sensitive: Bool

    var body: some View {
        WidgetChrome(link: link, label: label, background: .clear) {
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: symbol).font(.caption2)
                    Text(value)
                        .font(WidgetFonts.Value.small.font)
                        .lineLimit(1)
                        .minimumScaleFactor(0.5)
                        .widgetAccentable()
                        .privacySensitive(sensitive)
                    if let unit = unit, value != Format.missing {
                        Text(unit).font(.caption2).lineLimit(1)
                    }
                }
                .padding(4)
            }
        }
    }
}
