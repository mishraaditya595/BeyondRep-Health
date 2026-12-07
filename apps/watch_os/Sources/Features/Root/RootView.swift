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
    case routeHistory
    case routePreview(String)
    /// The Next program workout, or the plan with this id.
    case today
    case plan(String)
    case recovery
}

/// Home and Train are two vertical pages (the crown scrolls between them);
/// a tap on a tile, the hero or the status line pushes a detail screen.
struct RootView: View {
    @ObservedObject var model: AppModel
    @State private var page: WatchPage = .home
    @State private var path: [WatchRoute] = []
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
        NavigationStack(path: $path) {
            TabView(selection: $page) {
                HomePage(glance: model.glance, syncLine: model.syncLine, update: model.updateNotice, page: $page)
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
        .onOpenURL { url in open(url) }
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

    /// A complication tap only navigates; it never starts a workout. A
    /// running workout is already the root screen, so `workout` changes nothing.
    private func open(_ url: URL) {
        guard let link = WatchLink(url: url) else { return }
        path = []
        switch link {
        case .home: page = .home
        case .train: page = .train
        case .workout: break
        case .today: path = [.today]
        case .energy: path = [.readiness]
        case .sleep: path = [.metric(.sleep)]
        case .heart: path = [.metric(.restingHr)]
        case .hrv: path = [.metric(.hrv)]
        case .steps: path = [.metric(.steps)]
        case .recovery: path = [.recovery]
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
            SyncView(line: model.syncLine, waiting: model.waiting, update: model.updateNotice)
        case .activities:
            ActivityStartView(model: model)
        case .routeHistory:
            RouteHistoryView(model: model)
        case .routePreview(let id):
            RoutePreviewView(model: model, workoutId: id)
        case .today:
            PlanPreviewView(model: model, planId: nil)
        case .plan(let id):
            PlanPreviewView(model: model, planId: id)
        case .recovery:
            RecoveryDetailView(groups: model.recoveryGroups)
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
                NavigationLink("Local route history", value: WatchRoute.routeHistory)
                ForEach(ActivitySession.Kind.allCases, id: \.self) { kind in
                    Button(kind == .hike ? "Hike" : "Outdoor " + kind.rawValue) {
                        Task { await model.startActivity(kind: kind, indoor: false) }
                    }
                    .frame(minHeight: 44)
                    if kind != .hike {
                        Button("Indoor " + kind.rawValue) {
                            Task { await model.startActivity(kind: kind, indoor: true) }
                        }
                        .frame(minHeight: 44)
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
                // Paused is a word, not only a button that reads Resume.
                if activity.phase == .paused {
                    Text("Paused").font(.caption).foregroundStyle(Palette.caution)
                }
                TimelineView(.periodic(from: .now, by: 1)) { context in
                    let seconds = activity.movingSeconds(atMs: Int64(context.date.timeIntervalSince1970 * 1000))
                    metric("Moving time", String(format: "%d:%02d", seconds / 60, seconds % 60),
                           spoken: "Moving time \(seconds / 60) minutes \(seconds % 60) seconds")
                }
                if let meters = activity.distanceMeters {
                    let km = String(format: "%.2f", Double(meters) / 1000)
                    metric("Distance", "\(km) km", spoken: "Distance \(km) kilometres")
                } else {
                    metric("Distance", "\u{2014}", spoken: "Distance unavailable")
                }
                if let error = model.activityError { Text(error).font(.caption2) }
                if activity.phase == .finishing {
                    Button("Retry save") { model.retryActivityFinish() }.frame(minHeight: 44)
                } else {
                    Button(activity.phase == .paused ? "Resume" : "Pause") {
                        model.activityAction(activity.phase == .paused ? "resume" : "pause")
                    }
                    .frame(minHeight: 44)
                    Button("Finish activity") { model.activityAction("finish") }.frame(minHeight: 44)
                    Button("Discard", role: .destructive) { confirming = true }.frame(minHeight: 44)
                }
            }
            .disabled(model.isStarting)
            .padding(.horizontal, 8)
        }
        .confirmationDialog("Discard activity?", isPresented: $confirming) {
            Button("Discard", role: .destructive) { model.activityAction("discard") }
        }
    }

    /// One screen-reader stop per metric: its name read with its value.
    private func metric(_ name: String, _ value: String, spoken: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name).font(.caption2).foregroundStyle(Palette.secondary)
            Text(value).font(.title3.weight(.semibold).monospacedDigit())
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(spoken)
    }
}


/// Private on-device preview only: no map tiles, network or Health samples.
private struct RouteHistoryView: View {
    @ObservedObject var model: AppModel
    var body: some View {
        List {
            if model.routeHistory.isEmpty {
                Text("No local routes").font(.caption)
            }
            ForEach(model.routeHistory) { entry in
                NavigationLink(value: WatchRoute.routePreview(entry.id)) {
                    VStack(alignment: .leading) {
                        Text(entry.kind.capitalized)
                        Text(Date(timeIntervalSince1970: Double(entry.completedAtMs)/1000), style: .date)
                            .font(.caption2)
                        Text("\(entry.pointCount) points").font(.caption2)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .navigationTitle("Routes")
    }
}

private struct RoutePreviewView: View {
    @ObservedObject var model: AppModel
    let workoutId: String
    var body: some View {
        let segments = model.routePreview(workoutId)
        VStack {
            if segments.isEmpty {
                Text("Route unavailable")
            } else {
                Canvas { context, size in
                    let all = segments.flatMap { $0 }
                    guard let first = all.first else { return }
                    var minLat = Double(first.latitudeE7), maxLat = minLat
                    var minLon = Double(first.longitudeE7), maxLon = minLon
                    for point in all {
                        minLat = min(minLat, Double(point.latitudeE7))
                        maxLat = max(maxLat, Double(point.latitudeE7))
                        minLon = min(minLon, Double(point.longitudeE7))
                        maxLon = max(maxLon, Double(point.longitudeE7))
                    }
                    let span = max(maxLat-minLat, maxLon-minLon, 1)
                    let scale = max(0, min(size.width, size.height)-12) / span
                    for segment in segments {
                        var path = Path()
                        for (index, point) in segment.enumerated() {
                            let p = CGPoint(x: size.width/2 + (Double(point.longitudeE7)-(minLon+maxLon)/2)*scale,
                                            y: size.height/2 - (Double(point.latitudeE7)-(minLat+maxLat)/2)*scale)
                            if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
                            if segment.count == 1 {
                                path.addEllipse(in: CGRect(x:p.x-2,y:p.y-2,width:4,height:4))
                            }
                        }
                        context.stroke(path, with: .color(.primary), lineWidth: 2)
                    }
                }
                .frame(height: 115)
                .accessibilityElement()
                .accessibilityLabel("Local route outline")
                Text("Route outline · no map").font(.caption2)
            }
        }
        .navigationTitle("Route")
    }
}
