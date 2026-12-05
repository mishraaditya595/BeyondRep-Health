import SwiftUI
import WidgetKit

/// Training streak (small): weeks in a row with training. Training data, visible on a locked device.
struct StreakWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "streak", provider: SnapshotProvider()) { entry in
            StreakView(entry: entry)
        }
        .configurationDisplayName("Training streak")
        .description("Weeks in a row with training")
        .supportedFamilies([.systemSmall])
    }
}

struct StreakView: View {
    let entry: SnapshotEntry

    var body: some View {
        CardView(WidgetContent.streak(entry.inputs)) { stats in
            ForEach(stats.stats.indices, id: \.self) { index in
                StatBlock(stats.stats[index], sensitive: false)
            }
        }
    }
}
