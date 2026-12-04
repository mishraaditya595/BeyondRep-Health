import SwiftUI
import WidgetKit

/// Heart (small): resting heart rate and HRV. Health values are privacy sensitive.
struct HeartWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "heart", provider: SnapshotProvider()) { entry in
            HeartView(entry: entry)
        }
        .configurationDisplayName("Heart")
        .description("Resting heart rate and HRV")
        .supportedFamilies([.systemSmall])
    }
}

struct HeartView: View {
    let entry: SnapshotEntry

    var body: some View {
        CardView(WidgetContent.heart(entry.inputs)) { stats in
            PairedStats(stats: stats, sensitive: true)
        }
    }
}
