import SwiftUI
import WidgetKit

/// The 10 complication kinds (watch faces and the Smart Stack). Grouped into two nested bundles,
/// as the phone extension does, to stay clear of the WidgetBundleBuilder child limit.
@main
struct BeyondRepWatchWidgetsBundle: WidgetBundle {
    var body: some Widget {
        TrainingComplications().body
        HealthComplications().body
    }
}

struct TrainingComplications: WidgetBundle {
    var body: some Widget {
        NextWorkoutComplication()
        TrainComplication()
        WeeklyComplication()
        RecoveryComplication()
    }
}

struct HealthComplications: WidgetBundle {
    var body: some Widget {
        EnergyComplication()
        SleepComplication()
        RestingHRComplication()
        HRVComplication()
        StepsComplication()
        ActiveKcalComplication()
    }
}
