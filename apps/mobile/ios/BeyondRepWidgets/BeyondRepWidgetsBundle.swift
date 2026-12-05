import SwiftUI
import WidgetKit

/// All 17 widget kinds: 13 home screen kinds (the same as Android) and 4 Lock Screen-only kinds.
/// A WidgetBundleBuilder block takes a limited number of children, so the kinds are grouped into
/// nested bundles of at most 10.
@main
struct BeyondRepWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TrainingWidgets().body
        HealthWidgets().body
        LockScreenWidgets().body
    }
}

struct TrainingWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        NextWorkoutWidget()
        WeeklyWidget()
        RecoveryWidget()
        VolumeWidget()
        StreakWidget()
    }
}

struct HealthWidgets: WidgetBundle {
    var body: some Widget {
        EnergyWidget()
        SleepWidget()
        HealthOverviewWidget()
        ActivityWidget()
        HeartWidget()
        BodyWidget()
        MetricWidget()
    }
}

struct LockScreenWidgets: WidgetBundle {
    var body: some Widget {
        TrainWidget()
        StepsWidget()
        RestingHRWidget()
        HRVWidget()
    }
}
