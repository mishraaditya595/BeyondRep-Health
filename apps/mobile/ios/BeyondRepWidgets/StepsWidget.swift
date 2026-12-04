import SwiftUI
import WidgetKit

/// Steps (Lock Screen circular and inline). Health values are privacy sensitive.
struct StepsWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "steps", provider: SnapshotProvider()) { entry in
            StepsView(entry: entry)
        }
        .configurationDisplayName("Steps")
        .description("Steps today")
        .supportedFamilies([.accessoryCircular, .accessoryInline])
    }
}

struct StepsView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline:
            InlineLine(kind: .steps, inputs: entry.inputs, sensitive: true)
        default:
            switch WidgetContent.steps(entry.inputs) {
            case .noSnapshot:
                NoSnapshotView()
            case let .ready(stats, _, link):
                let stat = stats.stats.first
                CircularValue(
                    symbol: "figure.walk", value: stat?.value ?? Format.missing,
                    unit: stat?.unit.map { WidgetUI.text($0) }, link: link,
                    label: WidgetUI.describe(stats.contentDescription), sensitive: true
                )
            }
        }
    }
}
