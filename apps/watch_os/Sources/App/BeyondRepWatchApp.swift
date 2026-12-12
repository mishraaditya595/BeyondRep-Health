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

    /// Background refresh: schedule the next one first (so the chain goes on even when this task
    /// expires or the app is suspended mid-read), re-read the watch's HealthKit values (which
    /// rewrites the complication file and reloads the timelines) and finish the task. A
    /// WatchConnectivity wake also re-reads once the phone's transfers are in: the wake is free,
    /// and a new phone count needs a new steps baseline.
    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            if task is WKApplicationRefreshBackgroundTask {
                Self.scheduleRefresh()
                let completion = TaskCompletion()
                // The system ends the app if a read outlasts the task; finish cleanly instead.
                task.expirationHandler = {
                    if completion.claim() { task.setTaskCompletedWithSnapshot(false) }
                }
                Task { @MainActor in
                    Self.model?.startBackgroundHealth()
                    await Self.model?.backgroundHealthRefresh()
                    if completion.claim() { task.setTaskCompletedWithSnapshot(false) }
                }
            } else if task is WKWatchConnectivityRefreshBackgroundTask {
                let completion = TaskCompletion()
                task.expirationHandler = {
                    if completion.claim() { task.setTaskCompletedWithSnapshot(false) }
                }
                // Keep it until the phone's pending transfers are delivered (PhoneLink handles them).
                Task { @MainActor in
                    var waited = 0
                    while WCSession.default.hasContentPending && waited < 20 {
                        try? await Task.sleep(nanoseconds: 500_000_000)
                        waited += 1
                    }
                    await Self.model?.backgroundHealthRefresh()
                    if completion.claim() { task.setTaskCompletedWithSnapshot(false) }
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

/// Lets a background task be completed exactly once: its expiration handler and the normal end
/// of the work can both get there, and WatchKit must be told only once. Only the first `claim()`
/// returns true. The expiration handler may run on any thread, so a lock guards the flag.
final class TaskCompletion: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !done else { return false }
        done = true
        return true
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
                // `initial`: also once at launch, so a cold launch straight into
                // .active counts as the foreground (no change would follow).
                .onChange(of: scenePhase, initial: true) { oldPhase, phase in
                    // Before the calls below, so their complication reloads know the phase.
                    model.isForeground = phase == .active
                    if phase == .active {
                        model.pruneStale()
                        model.refresh()
                        model.sendQueued()
                        model.startPeriodicHealthRefresh()
                        model.startBackgroundHealth()
                        Task { await model.refreshWatchHealth() }
                    } else if phase != oldPhase {
                        // Leaving .active. The launch call in .inactive or .background
                        // (both phases equal) does nothing more: nothing periodic runs
                        // yet, and applicationDidFinishLaunching scheduled the refresh.
                        model.stopPeriodicHealthRefresh()
                        if phase == .background { WatchAppDelegate.scheduleRefresh() }
                    }
                }
        }
    }
}
