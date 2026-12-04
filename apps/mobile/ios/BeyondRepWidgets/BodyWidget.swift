import SwiftUI
import WidgetKit

/// Body weight (small): the latest weight and its date. Health values are privacy sensitive.
struct BodyWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "body", provider: SnapshotProvider()) { entry in
            BodyView(entry: entry)
        }
        .configurationDisplayName("Body weight")
        .description("Your latest body weight")
        .supportedFamilies([.systemSmall])
    }
}

struct BodyView: View {
    let entry: SnapshotEntry

    var body: some View {
        CardView(WidgetContent.body(entry.inputs)) { stats in
            ForEach(stats.stats.indices, id: \.self) { index in
                StatBlock(stats.stats[index], sensitive: true)
            }
        }
    }
}
