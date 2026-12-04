import SwiftUI
import WidgetKit

/// Health overview (large): energy, sleep, resting HR, HRV, steps, active kcal and weight in a
/// two-column grid, with one "As of" line when values are stale. Values are privacy sensitive.
struct HealthOverviewWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "health_overview", provider: SnapshotProvider()) { entry in
            HealthOverviewView(entry: entry)
        }
        .configurationDisplayName("Health overview")
        .description("Energy, sleep, heart, activity and weight together")
        .supportedFamilies([.systemLarge])
    }
}

struct HealthOverviewView: View {
    let entry: SnapshotEntry

    var body: some View {
        CardView(WidgetContent.healthOverview(entry.inputs)) { stats in
            if let shared = sharedMessage(stats) {
                StateMessage(WidgetUI.text(shared))
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(stride(from: 0, to: stats.stats.count, by: 2)), id: \.self) { start in
                        HStack(alignment: .top, spacing: 12) {
                            GridStat(stat: stats.stats[start])
                                .frame(maxWidth: .infinity, alignment: .leading)
                            if start + 1 < stats.stats.count {
                                GridStat(stat: stats.stats[start + 1])
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                Spacer(minLength: 0)
                                    .frame(maxWidth: .infinity)
                            }
                        }
                    }
                    if let note = stats.stats.compactMap({ $0.note }).first(where: { $0.res == .asOf }) {
                        SecondaryLine(WidgetUI.text(note), droppable: true)
                    }
                }
            }
        }
    }
}

/// Label, then the value (or its message); energy's "N days to learn" is the one non-"As of" note.
struct GridStat: View {
    let stat: Stat

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            SecondaryLine(WidgetUI.text(stat.label))
            if let message = stat.message {
                SecondaryLine(WidgetUI.text(message))
            } else {
                MetricValue(
                    stat.value, colour: stat.colour, size: .small, unit: stat.unit.map { WidgetUI.text($0) },
                    sensitive: true
                )
            }
            if let note = stat.note, note.res != .asOf {
                SecondaryLine(WidgetUI.text(note), droppable: true)
            }
        }
    }
}
