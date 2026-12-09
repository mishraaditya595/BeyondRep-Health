import HealthKit
import SwiftUI
import WatchConnectivity
import WatchKit
#if canImport(BeyondRepWatchCore)
import BeyondRepWatchCore
#endif

/// Receives the launch the iPhone asks for (`startWatchApp(with:)`) when a
/// workout starts on the phone. The model decides whether to join.
final class WatchAppDelegate: NSObject, WKApplicationDelegate {
    /// Set by `BeyondRepWatchApp` once the model exists.
    @MainActor static weak var model: AppModel?

    func applicationDidFinishLaunching() {
        Self.scheduleRefresh()
        Task { @MainActor in Self.model?.startBackgroundHealth() }
    }

    /// Asks the system for the next background refresh; it is a hint, not a promise.
    static func scheduleRefresh() {
        WKApplication.shared().scheduleBackgroundRefresh(
            withPreferredDate: BackgroundRefreshPlan.nextDate(after: Date()), userInfo: nil
        ) { _ in }
    }

    /// Background refresh: re-read the watch's HealthKit values (which rewrites the complication
    /// file and reloads the timelines), schedule the next one and finish the task.
    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            if task is WKApplicationRefreshBackgroundTask {
                // The system ends the app if a read outlasts the task; finish cleanly instead.
                task.expirationHandler = { task.setTaskCompletedWithSnapshot(false) }
                Task { @MainActor in
                    Self.model?.startBackgroundHealth()
                    await Self.model?.backgroundHealthRefresh()
                    Self.scheduleRefresh()
                    task.setTaskCompletedWithSnapshot(false)
                }
            } else if task is WKWatchConnectivityRefreshBackgroundTask {
                // Keep it until the phone's pending transfers are delivered (PhoneLink handles them).
                Task { @MainActor in
                    var waited = 0
                    while WCSession.default.hasContentPending && waited < 20 {
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        waited += 1
                    }
                    task.setTaskCompletedWithSnapshot(false)
                }
            } else {
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }

    func handle(_ workoutConfiguration: HKWorkoutConfiguration) {
        Task { @MainActor in
            await Self.model?.joinPhoneWorkout(configuration: workoutConfiguration)
        }
    }
}

@main
struct BeyondRepWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchAppDelegate.self) private var delegate
    @StateObject private var model: AppModel
    private let link: PhoneLink
    @Environment(\.scenePhase) private var scenePhase

    init() {
        let model = AppModel()
        _model = StateObject(wrappedValue: model)
        WatchAppDelegate.model = model
        link = PhoneLink(model: model)
    }

    var body: some Scene {
        WindowGroup {
            RootView(model: model)
                .onChange(of: scenePhase) { _, phase in
                    if phase == .active {
                        model.pruneStale()
                        model.refresh()
                        model.sendQueued()
                        model.startPeriodicHealthRefresh()
                        model.startBackgroundHealth()
                        Task { await model.refreshWatchHealth() }
                    } else {
                        model.stopPeriodicHealthRefresh()
                        if phase == .background { WatchAppDelegate.scheduleRefresh() }
                    }
                }
        }
    }
}
