import SwiftUI
import WidgetKit

/// Metric (small): the one metric chosen with Edit Widget (default Energy). Health and energy
/// metrics are privacy sensitive; training metrics are not.
struct MetricWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: "metric", intent: MetricIntent.self, provider: MetricProvider()) { entry in
            MetricView(entry: entry)
        }
        .configurationDisplayName("Metric")
        .description("One number of your choice")
        .supportedFamilies([.systemSmall])
    }
}

struct MetricView: View {
    let entry: MetricEntry

    var body: some View {
        CardView(WidgetContent.metric(entry.inputs, entry.metric)) { stats in
            ForEach(stats.stats.indices, id: \.self) { index in
                StatBlock(stats.stats[index], sensitive: entry.metric.isHealth)
            }
        }
    }
}
