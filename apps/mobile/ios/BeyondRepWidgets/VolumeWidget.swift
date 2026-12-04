import SwiftUI
import WidgetKit

/// Training volume (small): this week's volume with its unit. Training data, visible on a locked device.
struct VolumeWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "volume", provider: SnapshotProvider()) { entry in
            VolumeView(entry: entry)
        }
        .configurationDisplayName("Training volume")
        .description("Training volume this week")
        .supportedFamilies([.systemSmall])
    }
}

struct VolumeView: View {
    let entry: SnapshotEntry

    var body: some View {
        CardView(WidgetContent.volume(entry.inputs)) { stats in
            ForEach(stats.stats.indices, id: \.self) { index in
                StatBlock(stats.stats[index], sensitive: false)
            }
        }
    }
}
