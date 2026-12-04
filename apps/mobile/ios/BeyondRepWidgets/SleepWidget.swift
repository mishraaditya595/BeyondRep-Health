import SwiftUI
import WidgetKit

/// Sleep: small and medium (medium adds deep, REM and core bars); Lock Screen circular, rectangular
/// and inline. Sleep values are privacy sensitive.
struct SleepWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "sleep", provider: SnapshotProvider()) { entry in
            SleepView(entry: entry)
        }
        .configurationDisplayName("Sleep")
        .description("Time asleep and sleep score")
        .supportedFamilies([
            .systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline,
        ])
    }
}

struct SleepView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let content = WidgetContent.sleep(entry.inputs)
        switch family {
        case .accessoryInline:
            InlineLine(kind: .sleep, inputs: entry.inputs, sensitive: true)
        case .accessoryCircular:
            switch content {
            case .noSnapshot:
                NoSnapshotView()
            case let .ready(sleep, _, link):
                CircularValue(
                    symbol: "bed.double.fill", value: sleep.asleep, unit: nil, link: link,
                    label: WidgetUI.describe(sleep.contentDescription), sensitive: true
                )
            }
        case .accessoryRectangular:
            SleepRectangular(content: content)
        default:
            CardView(content) { sleep in
                HStack(alignment: .top, spacing: 12) {
                    SleepSummary(sleep: sleep)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if family == .systemMedium && sleep.message == nil {
                        SleepStages(sleep: sleep)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
        }
    }
}

struct SleepSummary: View {
    let sleep: SleepBody

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            CardLabel(WidgetUI.text(WidgetText(res: .labelSleep)))
            if let message = sleep.message {
                StateMessage(WidgetUI.text(message))
            } else {
                MetricValue(sleep.asleep, colour: sleep.colour, size: .large, sensitive: true)
                SecondaryLine(WidgetUI.labelled(WidgetText(res: .labelSleepScore), sleep.score), sensitive: true)
                if let note = sleep.note {
                    SecondaryLine(WidgetUI.text(note), droppable: true)
                }
            }
        }
    }
}

/// Deep, REM and core, each a bar against the longest stage and its duration. While values are
/// redacted the bars show only their track: their lengths would reveal the stage proportions.
struct SleepStages: View {
    let sleep: SleepBody
    @Environment(\.redactionReasons) private var redaction

    var body: some View {
        let longest = redaction.contains(.privacy) ? 0 : (sleep.bars.compactMap { $0.minutes }.max() ?? 0)
        VStack(alignment: .leading, spacing: 6) {
            ForEach(sleep.bars.indices, id: \.self) { index in
                let bar = sleep.bars[index]
                HStack(spacing: 6) {
                    SecondaryLine(WidgetUI.text(bar.label))
                    Spacer(minLength: 4)
                    LoadBar(
                        fraction: longest > 0 ? Float(bar.minutes ?? 0) / Float(longest) : 0,
                        colour: sleep.colour, width: 40
                    )
                    .privacySensitive()
                    SecondaryLine(bar.value, sensitive: true)
                }
            }
        }
    }
}

/// Lock Screen rectangular: asleep time and score.
struct SleepRectangular: View {
    let content: Content<SleepBody>

    var body: some View {
        switch content {
        case .noSnapshot:
            NoSnapshotView()
        case let .ready(sleep, _, link):
            WidgetChrome(link: link, label: WidgetUI.describe(sleep.contentDescription), background: .clear) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(WidgetUI.text(WidgetText(res: .labelSleep))).font(WidgetFonts.title)
                    if let message = sleep.message {
                        Text(WidgetUI.text(message)).font(WidgetFonts.secondary).lineLimit(2)
                    } else {
                        Text(sleep.asleep)
                            .font(WidgetFonts.Value.medium.font)
                            .widgetAccentable()
                            .privacySensitive()
                        Text(WidgetUI.labelled(WidgetText(res: .labelSleepScore), sleep.score))
                            .font(WidgetFonts.secondary)
                            .privacySensitive()
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
