import SwiftUI
import WidgetKit

/// Activity (small): steps and active kcal. Health values are privacy sensitive.
struct ActivityWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "activity", provider: SnapshotProvider()) { entry in
            ActivityView(entry: entry)
        }
        .configurationDisplayName("Activity")
        .description("Steps and active kcal today")
        .supportedFamilies([.systemSmall])
    }
}

struct ActivityView: View {
    let entry: SnapshotEntry

    var body: some View {
        CardView(WidgetContent.activity(entry.inputs)) { stats in
            PairedStats(stats: stats, sensitive: true)
        }
    }
}
