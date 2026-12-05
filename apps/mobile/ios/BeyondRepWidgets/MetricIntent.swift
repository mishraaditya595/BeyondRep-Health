import AppIntents
import Foundation
import WidgetKit

/// The 10 metrics the Metric widget can show; raw values are the `Metric` keys (the Android
/// MetricStore keys). Names match the Android picker (widget_metric_* strings).
enum MetricChoice: String, AppEnum {
    case energy = "energy"
    case sleep = "sleep"
    case steps = "steps"
    case activeKcal = "active_kcal"
    case restingHR = "resting_hr"
    case hrv = "hrv"
    case weight = "weight"
    case volume = "volume"
    case streak = "streak"
    case workoutsWeek = "workouts_week"

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Metric"

    static var caseDisplayRepresentations: [MetricChoice: DisplayRepresentation] = [
        .energy: "Energy",
        .sleep: "Sleep",
        .steps: "Steps",
        .activeKcal: "Active kcal",
        .restingHR: "Resting heart rate",
        .hrv: "HRV",
        .weight: "Body weight",
        .volume: "Training volume this week",
        .streak: "Weeks in a row",
        .workoutsWeek: "Workouts this week",
    ]

    var metric: Metric { Metric.fromKey(rawValue) }
}

extension Metric {
    /// Health and energy values are privacy sensitive; training values are not.
    var isHealth: Bool {
        switch self {
        case .energy, .sleep, .steps, .activeKcal, .restingHR, .hrv, .weight: return true
        case .volume, .streak, .workoutsWeek: return false
        }
    }
}

/// Edit Widget on the Metric widget: one metric, Energy by default.
struct MetricIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Choose a metric"
    static var description = IntentDescription("One number of your choice")

    @Parameter(title: "Metric", default: .energy)
    var metric: MetricChoice
}

struct MetricEntry: TimelineEntry {
    let date: Date
    let snapshot: Snapshot?
    let zone: TimeZone
    let metric: Metric

    var inputs: ContentInputs { ContentInputs(snapshot: snapshot, now: date, zone: zone) }
}

/// Same refresh rule as `SnapshotProvider`: entries at the refresh times, policy `.never` once a
/// snapshot exists and `.after` 15 minutes when there is none.
struct MetricProvider: AppIntentTimelineProvider {
    func placeholder(in context: Context) -> MetricEntry {
        MetricEntry(date: Date(), snapshot: nil, zone: .current, metric: .energy)
    }

    func snapshot(for configuration: MetricIntent, in context: Context) async -> MetricEntry {
        let metric = configuration.metric.metric
        if context.isPreview {
            let sample = SampleSnapshot.entry()
            return MetricEntry(date: sample.date, snapshot: sample.snapshot, zone: sample.zone, metric: metric)
        }
        return MetricEntry(date: Date(), snapshot: SnapshotStore.load(), zone: .current, metric: metric)
    }

    func timeline(for configuration: MetricIntent, in context: Context) async -> Timeline<MetricEntry> {
        let metric = configuration.metric.metric
        let snapshot = SnapshotStore.load()
        let zone = TimeZone.current
        let entries = RefreshTime.entryDates(snapshot: snapshot, now: Date(), zone: zone).map {
            MetricEntry(date: $0, snapshot: snapshot, zone: zone, metric: metric)
        }
        if snapshot == nil {
            return Timeline(entries: entries, policy: .after(Date().addingTimeInterval(15 * 60)))
        }
        return Timeline(entries: entries, policy: .never)
    }
}
