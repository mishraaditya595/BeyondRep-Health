import SwiftUI
import WidgetKit

/// Resting heart rate (Lock Screen circular and inline). Health values are privacy sensitive.
struct RestingHRWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "resting_hr", provider: SnapshotProvider()) { entry in
            RestingHRView(entry: entry)
        }
        .configurationDisplayName("Resting HR")
        .description("Resting heart rate")
        .supportedFamilies([.accessoryCircular, .accessoryInline])
    }
}

struct RestingHRView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline:
            InlineLine(kind: .restingHR, inputs: entry.inputs, sensitive: true)
        default:
            switch WidgetContent.restingHR(entry.inputs) {
            case .noSnapshot:
                NoSnapshotView()
            case let .ready(stats, _, link):
                let stat = stats.stats.first
                CircularValue(
                    symbol: "heart.fill", value: stat?.value ?? Format.missing,
                    unit: stat?.unit.map { WidgetUI.text($0) }, link: link,
                    label: WidgetUI.describe(stats.contentDescription), sensitive: true
                )
            }
        }
    }
}
