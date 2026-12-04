import SwiftUI
import WidgetKit

/// Energy: small; Lock Screen circular gauge, rectangular and inline. Energy values are privacy
/// sensitive.
struct EnergyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "energy", provider: SnapshotProvider()) { entry in
            EnergyView(entry: entry)
        }
        .configurationDisplayName("Energy")
        .description("Your energy score and band")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}

struct EnergyView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let content = WidgetContent.energy(entry.inputs)
        switch family {
        case .accessoryInline:
            InlineLine(kind: .energy, inputs: entry.inputs, sensitive: true)
        case .accessoryCircular:
            EnergyGauge(content: content)
        case .accessoryRectangular:
            EnergyRectangular(content: content)
        default:
            CardView(content) { energy in
                CardLabel(WidgetUI.text(WidgetText(res: .labelEnergy)))
                EnergyBlock(energy: energy)
            }
        }
    }
}

/// Score, band tag, learning or "As of" line; the message instead when health is not connected.
struct EnergyBlock: View {
    let energy: EnergyBody

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let message = energy.message {
                StateMessage(WidgetUI.text(message))
            } else {
                MetricValue(energy.score, colour: energy.colour, sensitive: true)
                if let band = energy.bandText {
                    TagText(WidgetUI.text(band), colour: energy.tagColour, sensitive: true)
                }
                if let learning = energy.learning {
                    SecondaryLine(WidgetUI.text(learning))
                }
                if let asOf = energy.asOf {
                    SecondaryLine(WidgetUI.text(WidgetText(res: .asOf, args: [asOf])), droppable: true)
                }
            }
        }
    }
}

/// Lock Screen circular: a 0-100 gauge with the score; "—" without a score, and while values are
/// redacted (the arc itself would show the score).
struct EnergyGauge: View {
    let content: Content<EnergyBody>
    @Environment(\.redactionReasons) private var redaction

    var body: some View {
        switch content {
        case .noSnapshot:
            NoSnapshotView()
        case let .ready(energy, _, link):
            WidgetChrome(link: link, label: WidgetUI.describe(energy.contentDescription), background: .clear) {
                if !redaction.contains(.privacy), let score = energy.scoreValue {
                    Gauge(value: Double(score), in: 0...100) {
                        Text(WidgetUI.text(WidgetText(res: .labelEnergy)))
                    } currentValueLabel: {
                        Text(energy.score).widgetAccentable()
                    }
                    .gaugeStyle(.accessoryCircular)
                    .privacySensitive()
                } else {
                    ZStack {
                        AccessoryWidgetBackground()
                        Text(Format.missing).font(WidgetFonts.title)
                    }
                }
            }
        }
    }
}

/// Lock Screen rectangular: score and band word, then "As of" (or the learning line or message).
struct EnergyRectangular: View {
    let content: Content<EnergyBody>

    var body: some View {
        switch content {
        case .noSnapshot:
            NoSnapshotView()
        case let .ready(energy, _, link):
            WidgetChrome(link: link, label: WidgetUI.describe(energy.contentDescription), background: .clear) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(WidgetUI.text(WidgetText(res: .labelEnergy))).font(WidgetFonts.title)
                    if let message = energy.message {
                        Text(WidgetUI.text(message)).font(WidgetFonts.secondary).lineLimit(2)
                    } else {
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(energy.score)
                                .font(WidgetFonts.Value.medium.font)
                                .widgetAccentable()
                                .privacySensitive()
                            if let band = energy.bandText {
                                Text(WidgetUI.text(band)).font(WidgetFonts.title).privacySensitive()
                            }
                        }
                        if let learning = energy.learning {
                            Text(WidgetUI.text(learning)).font(WidgetFonts.secondary)
                        } else if let asOf = energy.asOf {
                            Text(WidgetUI.text(WidgetText(res: .asOf, args: [asOf]))).font(WidgetFonts.secondary)
                        }
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
