import SwiftUI
import WidgetKit

/// HRV (Lock Screen circular and inline). Health values are privacy sensitive.
struct HRVWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "hrv", provider: SnapshotProvider()) { entry in
            HRVView(entry: entry)
        }
        .configurationDisplayName("HRV")
        .description("Heart rate variability")
        .supportedFamilies([.accessoryCircular, .accessoryInline])
    }
}

struct HRVView: View {
    let entry: SnapshotEntry
    @Environment(\.widgetFamily) private var family

    var body: some View {
        switch family {
        case .accessoryInline:
            InlineLine(kind: .hrv, inputs: entry.inputs, sensitive: true)
        default:
            switch WidgetContent.hrv(entry.inputs) {
            case .noSnapshot:
                NoSnapshotView()
            case let .ready(stats, _, link):
                let stat = stats.stats.first
                CircularValue(
                    symbol: "waveform.path.ecg", value: stat?.value ?? Format.missing,
                    unit: stat?.unit.map { WidgetUI.text($0) }, link: link,
                    label: WidgetUI.describe(stats.contentDescription), sensitive: true
                )
            }
        }
    }
}
