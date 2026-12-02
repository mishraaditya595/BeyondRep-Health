import SwiftUI
#if canImport(BeyondRepWatchCore)
import BeyondRepWatchCore
#endif

enum WatchPage: Hashable {
    case home, train
}

/// Where a tap on Home leads.
enum WatchRoute: Hashable {
    case metric(Metric)
    case readiness
    case sync
    case activities
    /// The Next program workout, or the plan with this id.
    case today
    case plan(String)
}

/// Home and Train are two vertical pages (the crown scrolls between them);
/// a tap on a tile, the hero or the status line pushes a detail screen.
struct RootView: View {
    @ObservedObject var model: AppModel
    @State private var page: WatchPage = .home
    @AppStorage("didShowTrainHint") private var didShowTrainHint = false

    private var isReady: Bool {
        if case .ready = model.glance { return true }
        return false
    }

    /// The hint shows once, after the phone has paired and sent a glance.
    private var showHint: Binding<Bool> {
        Binding(
            get: { !didShowTrainHint && isReady },
            set: { if !$0 { didShowTrainHint = true } })
    }

    private var isRecording: Bool {
        guard let status = model.workout?.status else { return false }
        return status == "active" || status == "paused"
    }

    var body: some View {
        Group {
            if let summary = model.summary {
                SummaryView(model: model, summary: summary)
            } else if let activity = model.activity {
                StandaloneActivityView(model: model, activity: activity)
            } else if isRecording {
                WorkoutView(model: model)
            } else if model.follower != nil {
                // A workout the iPhone owns (stage 5b).
                FollowerView(model: model)
            } else {
                browser
            }
        }
        .task { await model.restoreWorkout() }
    }

    private var browser: some View {
        NavigationStack {
            TabView(selection: $page) {
                HomePage(glance: model.glance, syncLine: model.syncLine, page: $page)
                    .tag(WatchPage.home)
                TrainPage(
                    glance: model.glance, canStart: model.canStart, isStarting: model.isStarting,
                    onQuickWorkout: { Task { await model.startWorkout(.quick()) } }
                )
                .tag(WatchPage.train)
            }
            .tabViewStyle(.verticalPage)
            .navigationDestination(for: WatchRoute.self) { route in
                destination(route)
            }
        }
        .fullScreenCover(isPresented: showHint) {
            TrainHintView { didShowTrainHint = true }
        }
        // The Home reads this watch's own health; the first time it asks for
        // permission. Also when the phone pairs while the Home is showing.
        .onAppear { Task { await model.homeAppeared() } }
        .onChange(of: isReady) { _, ready in
            if ready { Task { await model.homeAppeared() } }
        }
    }

    @ViewBuilder
    private func destination(_ route: WatchRoute) -> some View {
        switch route {
        case .metric(let metric):
            if let detail = model.detail(for: metric) {
                switch metric {
                case .sleep: SleepDetailView(detail: detail)
                case .restingHr: TrendDetailView(detail: detail, metric: metric, style: .line)
                case .hrv: TrendDetailView(detail: detail, metric: metric, style: .line)
                case .steps: TrendDetailView(detail: detail, metric: metric, style: .bars)
                }
            } else {
                NoDataView()
            }
        case .readiness:
            if case .ready(let glance) = model.glance, let line = glance.readiness {
                ReadinessDetailView(line: line, reason: glance.readinessReason, factors: glance.factors)
            } else {
                NoDataView()
            }
        case .sync:
            SyncView(line: model.syncLine, waiting: model.waiting)
        case .activities:
            ActivityStartView(model: model)
        case .today:
            PlanPreviewView(model: model, planId: nil)
        case .plan(let id):
            PlanPreviewView(model: model, planId: id)
        }
    }
}

/// A detail screen for a day that has no snapshot (for example after
/// midnight, before the phone refreshes).
struct NoDataView: View {
    var body: some View {
        Text(GlanceState.refreshCaption)
            .font(.footnote)
            .foregroundStyle(Palette.secondary)
            .padding()
            .frame(maxHeight: .infinity)
            .background(Palette.canvas)
    }
}

/// A standalone activity is owned by this watch; no phone connection needed.
private struct ActivityStartView: View {
    @ObservedObject var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("Start activity").watchTitle()
                ForEach(ActivitySession.Kind.allCases, id: \.self) { kind in
                    Button(kind == .hike ? "Hike" : "Outdoor " + kind.rawValue) {
                        Task { await model.startActivity(kind: kind, indoor: false) }
                    }
                    if kind != .hike {
                        Button("Indoor " + kind.rawValue) {
                            Task { await model.startActivity(kind: kind, indoor: true) }
                        }
                    }
                }
                if let error = model.activityError { Text(error).font(.caption2) }
            }
            .disabled(model.isStarting || !model.canStart)
            .padding(.horizontal, 8)
        }
    }
}

private struct StandaloneActivityView: View {
    @ObservedObject var model: AppModel
    let activity: ActivitySession
    @State private var confirming = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text(activity.name).watchTitle()
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = activity.movingSeconds(atMs: Int64(context.date.timeIntervalSince1970 * 1000))
                    Text(String(format: "%d:%02d", seconds / 60, seconds % 60))
                        .font(.title2.monospacedDigit())
                }
                Text(activity.distanceMeters.map { String(format: "%.2f km", Double($0) / 1000) } ?? "Distance unavailable")
                    .font(.headline.monospacedDigit())
                if let error = model.activityError { Text(error).font(.caption2) }
                if activity.phase == .finishing {
                    Button("Retry save") { model.retryActivityFinish() }
                } else {
                    Button(activity.phase == .paused ? "Resume" : "Pause") {
                        model.activityAction(activity.phase == .paused ? "resume" : "pause")
                    }
                    Button("Finish activity") { model.activityAction("finish") }
                    Button("Discard", role: .destructive) { confirming = true }
                }
            }
            .disabled(model.isStarting)
            .padding(.horizontal, 8)
        }
        .confirmationDialog("Discard activity?", isPresented: $confirming) {
            Button("Discard", role: .destructive) { model.activityAction("discard") }
        }
    }
}
