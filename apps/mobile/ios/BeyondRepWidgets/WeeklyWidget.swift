import SwiftUI
import WidgetKit

/// Weekly training: medium; Lock Screen circular ring and inline. Training values stay visible on a
/// locked device.
struct WeeklyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "weekly", provider: SnapshotProvider()) { entry in
            WeeklyView(entry: entry)
        }
        .configurationDisplayName("Weekly training")
        .description("Workouts this week, day by day, and training time")
        .supportedFamilies([.systemMedium, .accessoryCircular, .accessoryInline])
    }
}

struct WeeklyView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        let content = WidgetContent.weekly(entry.inputs)
        switch family {
        case .accessoryInline:
            InlineLine(kind: .weekly, inputs: entry.inputs, sensitive: false)
        case .accessoryCircular:
            WeekRing(content: content, week: entry.snapshot?.training.week)
        default:
            CardView(content) { week in
                CardLabel(WidgetUI.text(WidgetText(res: .labelWeekly)))
                WeekBlock(week: week)
                SecondaryLine(WidgetUI.labelled(WidgetText(res: .labelTrainingTime), week.trainingTime))
            }
        }
    }
}

/// Dots and the done/target line; "—" in secondary ink once the week is over.
struct WeekBlock: View {
    let week: WeekBody

    var body: some View {
        if let dots = week.dots {
            VStack(alignment: .leading, spacing: 4) {
                WeekDots(dots: dots, colour: week.colour)
                CardTitle(WidgetUI.text(week.summary))
            }
            .padding(.top, 4)
        } else {
            MetricValue(WidgetUI.text(week.summary), colour: week.colour, size: .small, sensitive: false)
        }
    }
}

/// Lock Screen circular: a ring of workouts done over the target with "3/4"; the done count alone
/// without a target; "—" after the week is over.
struct WeekRing: View {
    let content: Content<WeekBody>
    let week: Week?

    var body: some View {
        switch content {
        case .noSnapshot:
            NoSnapshotView()
        case let .ready(summary, _, link):
            WidgetChrome(link: link, label: WidgetUI.describe(summary.contentDescription), background: .clear) {
                if summary.dots != nil, let week = week, let target = week.target, target > 0 {
                    Gauge(value: Double(min(week.workoutsDone, target)), in: 0...Double(target)) {
                        Text(WidgetUI.text(WidgetText(res: .labelWeekly)))
                    } currentValueLabel: {
                        Text(Format.count(week.workoutsDone) + "/" + Format.count(target)).widgetAccentable()
                    }
                    .gaugeStyle(.accessoryCircularCapacity)
                } else {
                    ZStack {
                        AccessoryWidgetBackground()
                        Text(summary.dots != nil ? Format.count(week?.workoutsDone) : Format.missing)
                            .font(WidgetFonts.Value.small.font)
                            .widgetAccentable()
                    }
                }
            }
        }
    }
}
