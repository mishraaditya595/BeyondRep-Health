import SwiftUI
import WidgetKit

#if canImport(BeyondRepWatchCore)
import BeyondRepWatchCore
#endif

/// One complication kind, `in.beyondrep.watch.<kind>` (`WatchWidgetKind.widgetKind`, which the
/// app also reloads by), offering only the families of the
/// catalogue (a family the catalogue leaves out is not offered). The rectangular families of
/// Next workout, Energy, Weekly training and Muscle recovery also serve the Smart Stack.
func complication(kind: WatchWidgetKind, families: [WidgetFamily], description: String)
    -> some WidgetConfiguration
{
    let provider = ComplicationProvider(kind: kind)
    return StaticConfiguration(kind: kind.widgetKind, provider: provider) { entry in
        ComplicationView(entry: entry)
    }
    .configurationDisplayName(ComplicationLook.name(kind))
    .description(description)
    .supportedFamilies(families)
}

struct EnergyComplication: Widget {
    var body: some WidgetConfiguration {
        complication(
            kind: .energy,
            families: [.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner],
            description: "Your energy score and band")
    }
}

struct NextWorkoutComplication: Widget {
    var body: some WidgetConfiguration {
        complication(
            kind: .nextWorkout,
            families: [.accessoryCircular, .accessoryRectangular, .accessoryInline],
            description: "Your next workout, or Resume while one runs")
    }
}

struct TrainComplication: Widget {
    var body: some WidgetConfiguration {
        complication(
            kind: .train,
            families: [.accessoryCircular, .accessoryCorner],
            description: "Open Train, or resume a running workout")
    }
}

struct WeeklyComplication: Widget {
    var body: some WidgetConfiguration {
        complication(
            kind: .weekly,
            families: [.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner],
            description: "Workouts this week")
    }
}

struct SleepComplication: Widget {
    var body: some WidgetConfiguration {
        complication(
            kind: .sleep,
            families: [.accessoryCircular, .accessoryRectangular, .accessoryInline, .accessoryCorner],
            description: "Last night's sleep")
    }
}

struct RestingHRComplication: Widget {
    var body: some WidgetConfiguration {
        complication(
            kind: .restingHr,
            families: [.accessoryCircular, .accessoryInline, .accessoryCorner],
            description: "Resting heart rate")
    }
}

struct HRVComplication: Widget {
    var body: some WidgetConfiguration {
        complication(
            kind: .hrv,
            families: [.accessoryCircular, .accessoryInline, .accessoryCorner],
            description: "Heart rate variability")
    }
}

struct StepsComplication: Widget {
    var body: some WidgetConfiguration {
        complication(
            kind: .steps,
            families: [.accessoryCircular, .accessoryInline, .accessoryCorner],
            description: "Steps today")
    }
}

struct ActiveKcalComplication: Widget {
    var body: some WidgetConfiguration {
        complication(
            kind: .activeKcal,
            families: [.accessoryCircular, .accessoryInline, .accessoryCorner],
            description: "Active calories today, from your phone")
    }
}

struct RecoveryComplication: Widget {
    var body: some WidgetConfiguration {
        complication(
            kind: .recovery,
            families: [.accessoryCircular, .accessoryRectangular, .accessoryInline],
            description: "Estimated muscle recovery")
    }
}
