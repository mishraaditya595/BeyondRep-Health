import Foundation
import HealthKit
import CoreLocation
import SwiftUI
import WatchKit
import WidgetKit
#if canImport(BeyondRepWatchCore)
import BeyondRepWatchCore
#endif

/// Owns the watch journal and the glance the Home screen shows. All journal
/// access happens on the main actor, which is the one serial owner the
/// journal requires.
@MainActor
final class AppModel: ObservableObject {
    @Published private(set) var glance: GlanceState = .notPaired
    @Published private(set) var syncLine: SyncLine = .notPaired
    /// The iPhone or this watch runs an older app, so not everything syncs.
    @Published private(set) var updateNotice: UpdateNotice?
    @Published private(set) var isPhoneReachable = false
    /// The running (or just finished) workout. The controller is not
    /// observable, so every action bumps `revision` to redraw the screens.
    @Published private(set) var workout: WorkoutController?
    @Published private(set) var activity: ActivitySession?
    @Published private(set) var activityError: String?
    private var finishingActivityId: String?
    private var activityHeartbeat: Task<Void, Never>?
    private var activityCadence: UInt64?
    private var activityTerminal: ActivitySession?
    private var activityLastSentMs: Int64 = 0
    @Published private(set) var revision = 0
    /// True from a Start tap until the session is running, so a double tap
    /// cannot start two sessions while HealthKit asks for permission.
    @Published private(set) var isStarting = false
    @Published private(set) var summary: WorkoutSummary?
    @Published private(set) var waiting = WaitingWorkouts(waiting: 0, waitingOtherAccount: 0)
    /// Length of the rest in progress, for the ring.
    @Published private(set) var restTotalSeconds: Double = 90
    /// The workout the iPhone owns and this watch follows (stage 5b). Not
    /// observable: every change bumps `revision`. Nil when there is none.
    private(set) var follower: FollowerSession?
    let recorder = WorkoutRecorder()
    private var details: [Metric: DetailModel] = [:]

    /// What the watch read itself (sleep, steps, HRV, resting heart rate).
    /// Held in memory; the only on-disk copy is the protected complication
    /// file (`publishComplications`). Never written to the journal or
    /// `UserDefaults`, never sent to the phone, never logged. Dropped when
    /// the account changes and at midnight.
    private var held: HeldWatchHealth?
    /// The last 7 nights, last night's stages and the last 6 days' steps the
    /// watch read itself for the detail screens, held like `held` but never
    /// put in the complication file. Read only while the app is in the
    /// foreground, where the detail screens are seen.
    private var heldWeek: HeldWatchWeek?
    /// When the held week was read; nil once the app opens again.
    private var weekReadAt: Date?
    /// A week read is running, so a second one does not start beside it.
    private var isReadingWeek = false
    private let healthReader = HealthGlanceReader()
    /// Only the newest read may store its result.
    private var healthReadId = 0
    /// Set before the first await so two Home triggers never ask twice.
    private var didAskForHealth = false
    private var periodicHealthTask: Task<Void, Never>?
    /// The app's scene is active (set from the scene phase): complication
    /// reloads asked for now do not count against watchOS's daily budget.
    var isForeground = false {
        // Each time the app opens, the next health read also reads the week.
        didSet { if isForeground && !oldValue { weekReadAt = nil } }
    }
    /// Set by a time-zone change before its `refresh()`: the next
    /// `publishComplications` reloads every kind once and records each as
    /// reloaded now.
    private var reloadEveryKindOnPublish = false

    /// Sends the acks for what the inbox stored; set by `PhoneLink`.
    weak var link: PhoneLink?

    /// The live link to the iPhone (stage 5a): the mirrored workout session,
    /// else WatchConnectivity messages. Memory only, nothing is stored.
    private lazy var liveLink = LiveLink(recorder: recorder, phone: { [weak self] in self?.link })
    private var liveHeartbeat: Task<Void, Never>?
    /// Refusals that have no journal row (a command for another session),
    /// listed in the next states, newest last.
    private var extraRejections: [SessionStateBuilder.Rejection] = []
    /// A discard that is still telling the iPhone before it ends HealthKit.
    private var endingTask: Task<Void, Never>?

    /// Ticks every 5 s while following: resends, staleness, the 6 h rule and
    /// the 60 s wait for the first state.
    private var followerTicker: Task<Void, Never>?
    private var followerJoinedAt = Date()
    private var followerPersisted = false
    private var followerStarting = false
    private var followerLastJoinAt = Date.distantPast
    /// A restore that is running, so a launch by the iPhone waits for it
    /// before it decides whether the watch has its own session.
    private var restoreTask: Task<Void, Never>?
    /// The first state must arrive within this time of the launch.
    private static let followerConnectLimit: TimeInterval = 60
    private static let followerJoinEvery: TimeInterval = 30

    private let journal: WatchJournal?
    private let routeDirectory: URL?
    private var routeArchive: WatchRouteArchive?
    private var lastRouteLocation: CLLocation?
    private var routeEpoch: String?
    private var routePeerAccount: String?
    private var routePeerEnabled = false
    private var routeManifests: [String: RouteWire] = [:]
    private var routePeerSeen = Date.distantPast
    private var routePeerSentAtMs: Int64 = -1
    private let inbox: PhoneInbox?
    private var midnightTask: Task<Void, Never>?
    private var timeZoneObserver: NSObjectProtocol?

    private var restHapticTask: Task<Void, Never>?
    private var firedPulses: Set<Date> = []
    private var observedDeadline: Date?

    /// `journalURL` is for previews; the app uses its Application Support folder.
    init(journalURL: URL? = nil) {
        let url: URL?
        if let journalURL {
            url = journalURL
        } else {
            let support = try? FileManager.default.url(
                for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            url = support?.appendingPathComponent("beyondrep-watch.sqlite")
        }
        let journal = url.flatMap { try? WatchJournal(url: $0) }
        self.journal = journal
        self.routeDirectory = url?.deletingLastPathComponent().appendingPathComponent("activity-routes-v1", isDirectory: true)
        self.inbox = journal.map { PhoneInbox(journal: $0) }
        pruneStale()
        refresh()
        scheduleMidnightRefresh()
        observeTimeZone()
        recorder.onRemoteMessage = { [weak self] data in self?.receive(liveMessage: data) }
        recorder.onRouteLocations = { [weak self] locations in self?.recordRouteLocations(locations) }
    }

    deinit {
        liveHeartbeat?.cancel()
        activityHeartbeat?.cancel()
        midnightTask?.cancel()
        if let timeZoneObserver { NotificationCenter.default.removeObserver(timeZoneObserver) }
        followerTicker?.cancel()
        restHapticTask?.cancel()
        periodicHealthTask?.cancel()
    }

    func receive(applicationContext: [String: Any]) {
        let outcomes = try? inbox?.receive(applicationContext: applicationContext)
        refresh()
        if processRouteCleanups() { acknowledge(outcomes) }
        // A health snapshot changes what the phone's numbers are; read ours again.
        Task { await refreshWatchHealth() }
    }

    func receive(userInfo: [String: Any]) {
        let asOfBefore = phoneHealthAsOf(now: Date())
        let outcomes = try? inbox?.receive(userInfo: userInfo)
        refresh()
        if processRouteCleanups() { acknowledge(outcomes) }
        // An ack removes a sent workout; a new binding may free queued ones.
        sendQueued()
        // A new phone count needs a steps baseline for its as_of_utc; read ours again.
        if phoneHealthAsOf(now: Date()) != asOfBefore { Task { await refreshWatchHealth() } }
    }

    /// Tells the phone what the watch stored. An ack carries ids and a result
    /// only; the phone is the one that says "synced".
    private func acknowledge(_ outcomes: [AckOutcome]?) {
        guard let outcomes, !outcomes.isEmpty else { return }
        let now = Date()
        link?.send(acks: outcomes.map { AckBuilder.json(for: $0, messageId: UUID(), now: now) })
    }

    func setPhoneReachable(_ reachable: Bool) {
        isPhoneReachable = reachable
        refresh()
        if reachable {
            sendQueued()
            // The iPhone app just opened: show it the workout at once.
            broadcastLiveState()
        }
    }

    // MARK: Live link (the iPhone follows and controls a workout the watch owns)

    private static let liveTimestamp: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    /// The current `session_state` of `controller`. The send time has
    /// milliseconds: the iPhone keeps the newest state by it.
    private func liveStateMessage(for controller: WorkoutController) -> WatchMessage? {
        try? controller.sessionState(
            messageId: UUID().uuidString.lowercased(), sentAtUtc: Self.liveTimestamp.string(from: Date()),
            extraRejections: extraRejections)
    }

    /// Sends the state of the running workout on the live link, if there is one.
    func broadcastLiveState() {
        if let activity = activity ?? activityTerminal, boundAccount?.accountKey == activity.accountKey {
            if let message = activityMessage(activity) { liveLink.send(message) }
            return
        }
        guard let workout, let message = liveStateMessage(for: workout) else { return }
        liveLink.send(message)
    }

    /// A state after every journal change (`didAct`) and one every 30 s while
    /// a workout is active or paused, so the iPhone can tell a quiet link from
    /// a lost one.
    private func updateLiveHeartbeat() {
        let live = workout.map { $0.status == "active" || $0.status == "paused" } ?? false
        if live, liveHeartbeat == nil {
            liveHeartbeat = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 30 * 1_000_000_000)
                    if Task.isCancelled { return }
                    await self?.recorder.retryMirroringIfNeeded()
                    self?.broadcastLiveState()
                }
            }
        } else if !live {
            liveHeartbeat?.cancel()
            liveHeartbeat = nil
        }
    }

    /// A message from the iPhone on the live link (mirrored session or
    /// WatchConnectivity; both can deliver the same command, and a command id
    /// is applied once). Only `session_command` is read; everything is checked
    /// against this account and session by `WorkoutController.apply`.
    func receive(liveMessage data: Data) {
        if let phoneState = try? WatchMessage(json: data), case .sessionState = phoneState.body {
            receiveFollowerState(phoneState)
            return
        }
        guard let message = try? WatchMessage(json: data), case .sessionCommand(let command) = message.body else { return }
        if let activity, message.accountKey == activity.accountKey, command.sessionId.lowercased() == activity.id {
            handleActivityCommand(command, accountKey: message.accountKey)
            return
        }
        if let terminal = activityTerminal, message.accountKey == terminal.accountKey,
            command.sessionId.lowercased() == terminal.id {
            broadcastLiveState()
            return
        }
        guard let controller = workout, let outcome = try? controller.apply(message)
        else { return }
        switch outcome {
        case .needsFinish:
            Task { await completeFinish(controller) }
        case .applied:
            if controller.status == "abandoned" { wrapUpDiscard(controller) }
        case .rejected(.unknownSession):
            let id = command.commandId.lowercased()
            if !extraRejections.contains(where: { $0.commandId == id }) {
                extraRejections.append(SessionStateBuilder.Rejection(commandId: id, reason: "unknown_session"))
                extraRejections = Array(extraRejections.suffix(20))
            }
        case .rejected, .duplicate, .ignored:
            break
        }
        didAct()
    }

    func detail(for metric: Metric) -> DetailModel? {
        details[metric]
    }

    /// Drops a binding the phone has not refreshed for 90 days (never during or while
    /// starting a workout, never unsent workouts). Errors are ignored; the next call retries.
    func pruneStale() {
        guard !isStarting, workout == nil, follower == nil, activity == nil else { return }
        _ = try? journal?.pruneStale(nowMs: Int64(Date().timeIntervalSince1970 * 1000))
    }

    /// Recomputes the glance, the detail screens and the sync line; also
    /// called when the app becomes active.
    func refresh() {
        guard let journal else {
            publishComplications()
            return
        }
        if let activity, activity.accountKey != boundAccount?.accountKey {
            stopLocalRoute()
            self.activity = nil
            activityError = nil
            activityHeartbeat?.cancel()
            activityHeartbeat = nil
            activityCadence = nil
            if finishingActivityId == nil { recorder.discard() }
        }
        if activityTerminal?.accountKey != boundAccount?.accountKey { activityTerminal = nil }
        if routePeerAccount != boundAccount?.accountKey {
            resetRoutePeer()
            routePeerSentAtMs = -1
        }
        _ = processRouteCleanups()
        // The phone signed in as someone else: a followed workout is dropped.
        if let follower, boundAccount?.accountKey != follower.accountKey { endFollower(.discard(sessionId: follower.sessionId ?? "")) }
        let now = Date()
        // The held values are only ever for the account that is bound now.
        let watch = held?.ifCurrent(boundKey: boundAccount?.accountKey)
        if watch == nil { held = nil }
        let watchWeek = heldWeek?.ifCurrent(boundKey: boundAccount?.accountKey)
        if watchWeek == nil { heldWeek = nil }
        if let next = try? GlanceState.make(
            journal: journal, now: now, timeZone: .current, locale: .current, watch: watch)
        {
            glance = next
        }
        var next: [Metric: DetailModel] = [:]
        for metric in [Metric.sleep, .restingHr, .hrv, .steps] {
            if let detail = try? DetailModel.make(
                metric: metric, journal: journal, now: now, timeZone: .current, locale: .current,
                watch: watch, watchWeek: watchWeek)
            {
                next[metric] = detail
            }
        }
        details = next
        if let next = try? WaitingWorkouts.make(journal: journal) { waiting = next }
        updateNotice = UpdateNotice.of(phoneRevision: inbox?.phoneLinkRevision)
        revision += 1
        if let line = try? SyncLine.make(
            journal: journal, isPhoneReachable: isPhoneReachable, now: now, timeZone: .current,
            locale: .current)
        {
            syncLine = line
        }
        publishComplications()
    }

    // MARK: Complications

    /// The file the complications read (`ComplicationStore`): deleted when
    /// no account is bound or the journal did not open (so an earlier run's
    /// values never stay on the face), rewritten only when its content
    /// changed. watchOS gives each widget kind a daily budget of background
    /// reloads (foreground reloads are free), and steps change on most
    /// background wakes, so a reload on every write froze the face by
    /// evening. The kinds whose content changed
    /// (`ComplicationRefresh.changedKinds`) become pending, and the saved
    /// `ComplicationReloadGate` lets a pending kind reload in the foreground,
    /// when a value appears on a face that shows none (`urgentKinds`), or at
    /// most every 40 minutes in the background; each reload records whether
    /// the face now shows a value. The gate runs on every call, also when the
    /// file did not change, so the next wake catches up a reload it held
    /// back. After a time-zone change every kind reloads once here (one
    /// `reloadAllTimelines`) and is recorded as reloaded now. Errors are
    /// ignored and nothing is logged: the file holds health values.
    private func publishComplications() {
        let everyKind = reloadEveryKindOnPublish
        reloadEveryKindOnPublish = false
        guard let directory = ComplicationStore.groupDirectory() else { return }
        let store = ComplicationStore(directory: directory)
        guard journal != nil, let account = boundAccount else {
            if (try? store.update(nil)) == true || everyKind {
                WidgetCenter.shared.reloadAllTimelines()
                resetReloadGate()
            }
            return
        }
        let now = Date()
        let snapshot = ComplicationSnapshot.make(
            accountKey: account.accountKey, healthBody: healthBody(accountKey: account.accountKey, now: now),
            plansBody: plansBody(), watch: held?.ifCurrent(boundKey: account.accountKey),
            session: complicationSession(), now: now, timeZone: .current, uses24h: Self.uses24HourClock)
        let previous = store.read()
        let wrote = (try? store.update(snapshot)) == true
        // What the reloaded timelines read: unchanged, the earlier file is the same snapshot.
        let onFace: ComplicationSnapshot? = wrote ? snapshot : previous
        let gateStore = ComplicationReloadGateStore(directory: directory)
        let gate = gateStore.read()
        var changed = wrote
            ? ComplicationRefresh.changedKinds(old: previous, new: snapshot, now: now, timeZone: .current) : []
        var urgent = wrote
            ? ComplicationRefresh.urgentKinds(
                old: previous, new: snapshot, now: now, timeZone: .current, gate: gate) : []
        // A new time zone moves every timeline's entries: every kind reloads now, in the
        // background too, and the gate records each as reloaded now.
        if everyKind {
            changed = WatchWidgetKind.allCases
            urgent = WatchWidgetKind.allCases
        }
        let shows = ComplicationRefresh.showsValue(snapshot: onFace, now: now, timeZone: .current)
        let decision = gate.decide(
            changed: changed, urgent: urgent, shows: shows, now: now, foreground: isForeground)
        if decision.reload.count == WatchWidgetKind.allCases.count {
            WidgetCenter.shared.reloadAllTimelines()
        } else {
            for kind in decision.reload { WidgetCenter.shared.reloadTimelines(ofKind: kind.widgetKind) }
        }
        if decision.next != gate { try? gateStore.save(decision.next) }
    }

    /// Signed out (the file is gone, every timeline just reloaded to the
    /// open-app state): nothing is pending, and no kind waits for its
    /// interval.
    private func resetReloadGate() {
        guard let directory = ComplicationStore.groupDirectory() else { return }
        try? ComplicationReloadGateStore(directory: directory).save(ComplicationReloadGate())
    }

    /// Today's muscle groups from the phone's training summary; nil when
    /// the phone has not sent today's.
    var recoveryGroups: [ComplicationSnapshot.Group]? {
        guard let account = boundAccount else { return nil }
        let snapshot = ComplicationSnapshot.make(
            accountKey: account.accountKey, healthBody: nil, plansBody: plansBody(), watch: nil, session: nil,
            now: Date(), timeZone: .current, uses24h: false)
        guard let training = snapshot.training, training.localDate == snapshot.localDate, !training.recovery.isEmpty
        else { return nil }
        return training.recovery
    }

    private static var uses24HourClock: Bool {
        !(DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: .current) ?? "").contains("a")
    }

    private func healthBody(accountKey: String, now: Date) -> [String: Any]? {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        guard let message = try? journal?.health(accountKey: accountKey, forLocalDate: formatter.string(from: now)),
            case .healthSnapshot(_, let raw) = message.body
        else { return nil }
        return raw
    }

    /// The session the Resume complication shows: this watch's running
    /// workout or activity, else the one the phone owns and this watch follows.
    private func complicationSession() -> ComplicationSnapshot.Session? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        if let workout, isRecording(workout.status) {
            return .init(title: workout.name, startedAtUtc: formatter.string(from: workout.startedAt))
        }
        if let state = follower?.state, isRecording(state.status) {
            return .init(title: state.name, startedAtUtc: formatter.string(from: state.startedAt))
        }
        if let activity, activity.phase == .active || activity.phase == .paused {
            return .init(
                title: activity.name,
                startedAtUtc: formatter.string(from: Date(timeIntervalSince1970: Double(activity.startedAtMs) / 1000)))
        }
        return nil
    }

    private func isRecording(_ status: String) -> Bool { status == "active" || status == "paused" }

    // MARK: Health read by the watch

    /// Reads today's values from this watch's HealthKit store and redraws;
    /// in the foreground also the week for the detail screens, so they need
    /// no phone sync. Returns at once without an account binding: nothing is
    /// read for an unpaired watch. A failed or denied read leaves its value
    /// missing.
    func refreshWatchHealth() async {
        guard let key = boundAccount?.accountKey else { return }
        healthReadId += 1
        let id = healthReadId
        let now = Date()
        let phoneAsOf = phoneHealthAsOf(now: now)
        let read = await healthReader.read(now: now, timeZone: .current, phoneAsOfUtc: phoneAsOf)
        // A newer read started, or the account changed while HealthKit worked.
        guard id == healthReadId, boundAccount?.accountKey == key else { return }
        let before = held ?? HeldWatchHealth(accountKey: key, health: read.health)
        held = before.updated(accountKey: key, read: read.health, failed: read.failed, phoneAsOfUtc: phoneAsOf)
        refresh()
        await refreshWatchWeek(accountKey: key, now: now)
    }

    /// In the foreground, reads the detail screens' week after today's
    /// values have drawn, when `HeldWatchWeek.readIsDue` says so.
    private func refreshWatchWeek(accountKey key: String, now: Date) async {
        guard isForeground, !isReadingWeek,
            HeldWatchWeek.readIsDue(held: heldWeek, accountKey: key, readAt: weekReadAt, now: now, timeZone: .current)
        else { return }
        isReadingWeek = true
        let weekRead = await healthReader.readWeek(now: now, timeZone: .current)
        isReadingWeek = false
        // The account changed while HealthKit worked.
        guard boundAccount?.accountKey == key else { return }
        let beforeWeek = heldWeek ?? HeldWatchWeek(accountKey: key, week: weekRead.week)
        heldWeek = beforeWeek.updated(accountKey: key, read: weekRead.week, failed: weekRead.failed)
        weekReadAt = weekRead.failed.isEmpty ? now : nil
        refresh()
    }

    /// When the phone counted today's values (`as_of_utc` of today's snapshot for the bound
    /// account); the watch reads its steps baseline up to it. Nil without one.
    private func phoneHealthAsOf(now: Date) -> String? {
        guard let key = boundAccount?.accountKey else { return nil }
        return healthBody(accountKey: key, now: now)?["as_of_utc"] as? String
    }

    /// The Home is showing: asks for the HealthKit permission once (when
    /// HealthKit has not decided yet), reads, and keeps reading every 5
    /// minutes while the app is active.
    func homeAppeared() async {
        guard boundAccount != nil else { return }
        startPeriodicHealthRefresh()
        if !didAskForHealth {
            didAskForHealth = true
            if await healthReader.shouldRequestAuthorization() {
                await healthReader.requestAuthorization()
                startBackgroundHealth()
            }
        }
        await refreshWatchHealth()
    }

    /// HealthKit observer queries wake the app on new samples (needs the account binding: nothing
    /// is read for an unpaired watch). Call at launch, when active and after the permission answer.
    func startBackgroundHealth() {
        guard boundAccount != nil else { return }
        healthReader.startBackgroundDelivery { [weak self] in
            await self?.backgroundHealthRefresh()
        }
    }

    /// One background read at a time: wake-ups that arrive together (sleep, HRV and resting heart
    /// rate land in a burst) wait for the read in flight instead of starting their own, and the
    /// refresh task only finishes after the published result.
    func backgroundHealthRefresh() async {
        if let running = backgroundRead {
            await running.value
            return
        }
        let read = Task { await refreshWatchHealth() }
        backgroundRead = read
        await read.value
        backgroundRead = nil
    }

    private var backgroundRead: Task<Void, Never>?

    func startPeriodicHealthRefresh() {
        guard periodicHealthTask == nil else { return }
        periodicHealthTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 300 * 1_000_000_000)
                if Task.isCancelled { return }
                // Sample queries work during a workout, so this keeps reading then too.
                guard let self else { return }
                await self.refreshWatchHealth()
            }
        }
    }

    func stopPeriodicHealthRefresh() {
        periodicHealthTask?.cancel()
        periodicHealthTask = nil
    }


    // MARK: Following a workout the iPhone owns (stage 5b)

    /// The iPhone started a workout and launched the watch app. Joins only
    /// when the watch has an account binding and no session of its own;
    /// otherwise nothing starts. The HealthKit session starts at once (it
    /// collects heart rate and is the one `HKWorkout` this watch saves); the
    /// first `session_state` names the phone workout.
    func joinPhoneWorkout(configuration: HKWorkoutConfiguration) async {
        // A relaunch is still restoring a session of its own: wait for it.
        await restoreTask?.value
        guard let account = boundAccount, workout == nil, activity == nil, finishingActivityId == nil, follower == nil, !isStarting, summary == nil else { return }
        // Set before the first await so a second launch cannot join twice.
        let created = FollowerSession(accountKey: account.accountKey, makeId: { UUID().uuidString.lowercased() })
        follower = created
        followerStarting = true
        defer { followerStarting = false }
        followerJoinedAt = Date()
        followerLastJoinAt = .distantPast
        followerPersisted = false
        revision += 1
        await endingTask?.value
        guard follower === created else { return }
        recorder.prepareFollower(configuration: configuration)
        _ = await recorder.requestAuthorization()
        guard follower === created else { return }
        do {
            try await recorder.begin(workoutId: nil, at: Date(), configuration: configuration)
        } catch {
            // Without a HealthKit session there is no heart rate and no
            // HKWorkout: the watch does not follow.
            recorder.discard()
            if follower === created {
                follower = nil
                revision += 1
            }
            return
        }
        // The follower ended or was replaced while HealthKit started: this
        // session would run for nothing.
        guard follower === created else {
            recorder.discard()
            return
        }
        followerStarting = false
        startFollowerTicker()
        // The watch does not know the phone's session yet: ask for its state.
        sendFollowerJoin(sessionId: nil)
    }

    /// Picks a follower up after a relaunch: its row names the session and
    /// HealthKit kept the session alive. When HealthKit lost it, the one
    /// HKWorkout may still have been saved before the app died, and then only
    /// the link is missing.
    private func restoreFollower() async {
        guard let journal, let row = try? journal.follower() else { return }
        guard row.accountKey == boundAccount?.accountKey else {
            // Another account: never followed. The orphan policy ends the session.
            try? journal.clearFollower()
            return
        }
        if await recorder.recover(workoutId: row.sessionId) {
            follower = FollowerSession(
                accountKey: row.accountKey, makeId: { UUID().uuidString.lowercased() }, recovering: row.sessionId,
                now: Date())
            followerJoinedAt = Date()
            followerPersisted = true
            startFollowerTicker()
            sendFollowerJoin(sessionId: row.sessionId)
        } else {
            switch await recorder.savedWorkout(workoutId: row.sessionId) {
            case .found(let uuid):
                queueLink(sessionId: row.sessionId, accountKey: row.accountKey, healthkitWorkoutUuid: uuid)
            case .notFound:
                try? journal.clearFollower()
            case .failed:
                // HealthKit could not answer (locked store, query error): keep the row, try again next launch.
                break
            }
        }
    }

    private func sendFollowerJoin(sessionId: String?) {
        guard let follower else { return }
        followerLastJoinAt = Date()
        let message = WatchMessage(
            messageId: UUID().uuidString.lowercased(), sentAtUtc: Self.liveTimestamp.string(from: Date()),
            accountKey: follower.accountKey, body: .join(sessionId: sessionId))
        liveLink.send(message)
    }

    private func receiveFollowerState(_ message: WatchMessage) {
        guard let follower, !followerStarting else { return }
        if follower.state == nil, let incoming = PhoneWorkoutState(message: message), !incoming.isEnded,
            !FollowerSession.shouldJoin(
                boundAccountKey: boundAccount?.accountKey, state: incoming, hasOwnSession: workout != nil)
        {
            // Another account's workout: this watch is not part of it.
            endFollower(.discard(sessionId: incoming.sessionId))
            return
        }
        if let incoming = PhoneWorkoutState(message: message),
            incoming.accountKey == follower.accountKey,
            (follower.sessionId == nil || follower.sessionId == incoming.sessionId),
            !recorder.matchesActivity(kind: incoming.activity?.kind, indoor: incoming.activity?.indoor)
        {
            // Launch and state may race. Do not save a wrongly typed workout.
            endFollower(.discard(sessionId: incoming.sessionId))
            return
        }
        switch follower.receive(message, now: Date()) {
        case .accepted:
            if !followerPersisted, let sessionId = follower.sessionId, let journal {
                followerPersisted = true
                try? journal.saveFollower(
                    sessionId: sessionId, accountKey: follower.accountKey,
                    joinedAtMs: Int64(followerJoinedAt.timeIntervalSince1970 * 1000), phase: "following")
                recorder.adopt(workoutId: sessionId)
                // The phone sends its state again at once; later states keep it fresh.
                sendFollowerJoin(sessionId: sessionId)
            }
            // The HealthKit session follows the phone's pause so heart rate and
            // active energy are not counted while the workout is paused.
            switch follower.pauseTransition {
            case .pause: recorder.pause()
            case .resume: recorder.resume()
            case nil: break
            }
        case .ended(let end):
            if let sessionId = follower.sessionId { recorder.adopt(workoutId: sessionId) }
            endFollower(end)
        case .wrongAccount:
            endFollower(.discard(sessionId: follower.sessionId ?? ""))
        case .ignored:
            break
        }
        if self.follower != nil { scheduleFollowerRestHaptic() }
        revision += 1
    }

    /// Ends following. `finish` saves the one HKWorkout and queues the link;
    /// `discard` drops what HealthKit collected. Either way the iPhone has
    /// the workout, and the watch returns to Home.
    private func endFollower(_ end: FollowerEnd) {
        guard let current = follower else { return }
        follower = nil
        followerTicker?.cancel()
        followerTicker = nil
        restHapticTask?.cancel()
        firedPulses.removeAll()
        revision += 1
        switch end {
        case .finish(let sessionId):
            let previous = endingTask
            endingTask = Task { [weak self] in
                await previous?.value
                guard let self else { return }
                self.recorder.adopt(workoutId: sessionId)
                let uuid = await self.recorder.finish(at: Date())
                if let uuid {
                    self.queueLink(sessionId: sessionId, accountKey: current.accountKey, healthkitWorkoutUuid: uuid)
                } else {
                    // HealthKit denied or failed: no workout was saved, so nothing to link.
                    try? self.journal?.clearFollower()
                }
            }
        case .discard:
            try? journal?.clearFollower()
            recorder.discard()
        }
    }

    /// Commits the `workout_link` (and drops the follower row) in the
    /// journal, then sends it. It is resent until the phone acks it.
    private func queueLink(sessionId: String, accountKey: String, healthkitWorkoutUuid: String) {
        let message = WatchMessage(
            messageId: UUID().uuidString.lowercased(), sentAtUtc: Self.liveTimestamp.string(from: Date()),
            accountKey: accountKey, body: .workoutLink(workoutId: sessionId, healthkitWorkoutUuid: healthkitWorkoutUuid))
        _ = try? journal?.queueWorkoutLink(message)
        sendQueued()
        revision += 1
    }

    private func startFollowerTicker() {
        followerTicker?.cancel()
        followerTicker = Task { [weak self] in
            var beats = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5 * 1_000_000_000)
                if Task.isCancelled { return }
                guard let self else { return }
                beats += 1
                if beats % 6 == 0 { await self.recorder.retryMirroringIfNeeded() }
                self.followerTick()
            }
        }
    }

    private func followerTick() {
        guard let follower else { return }
        let now = Date()
        if follower.sessionId == nil, now.timeIntervalSince(followerJoinedAt) >= Self.followerConnectLimit {
            // The iPhone never sent a state: leave, so no session runs for nothing.
            endFollower(.discard(sessionId: ""))
            return
        }
        if let end = follower.silenceEnd(now: now) {
            endFollower(end)
            return
        }
        // Join again every 30 s while following: the phone treats a watch as
        // following only while it hears from it (90 s lease). With no state, or a
        // stale one, the phone's end may also have been missed; it answers with
        // its state or, when the workout is over, an `ended` state.
        if now.timeIntervalSince(followerLastJoinAt) >= Self.followerJoinEvery {
            sendFollowerJoin(sessionId: follower.sessionId)
        }
        for json in follower.dueResends(now: now) { liveLink.send(json: json) }
        revision += 1
    }

    /// Builds one command with the follower and sends it. Shown as saved only
    /// when the phone lists it as applied. False when there is nothing to send
    /// (no follower, a stale view or an unknown set).
    @discardableResult
    func follow(_ make: (FollowerSession, Date) -> FollowerCommand?) -> Bool {
        guard let follower, let command = make(follower, Date()) else { return false }
        liveLink.send(json: command.json)
        revision += 1
        return true
    }

    func followerRetry(commandId: String) {
        guard let follower, let json = follower.retry(commandId: commandId, now: Date()) else { return }
        liveLink.send(json: json)
        revision += 1
    }

    func followerDismiss(commandId: String) {
        follower?.dismiss(commandId: commandId)
        revision += 1
    }

    // MARK: Workouts

    private var boundAccount: (accountKey: String, unit: String)? {
        try? journal?.binding()
    }

    /// The unit weights are entered in: the phone's unit (the binding).
    var inputUnit: String { boundAccount?.unit ?? "kg" }

    /// Starting needs an account binding (the phone signed in) and no workout running.
    var canStart: Bool { boundAccount != nil && workout == nil && activity == nil && finishingActivityId == nil && follower == nil }

    /// A stable id for this watch install, written into every event.
    private var deviceId: String {
        let key = "watchInstallationId"
        if let existing = UserDefaults.standard.string(forKey: key) { return existing }
        let made = "watch-" + UUID().uuidString.lowercased()
        UserDefaults.standard.set(made, forKey: key)
        return made
    }

    private func plansBody() -> [String: Any]? {
        guard let account = boundAccount, let message = try? journal?.plans(accountKey: account.accountKey),
            case .plansSnapshot(let raw) = message.body
        else { return nil }
        return raw
    }

    /// A fresh template (new exercise and set ids) of one plan, or of today's
    /// program workout when `planId` is nil.
    func template(planId: String?) -> WorkoutTemplate? {
        guard let raw = plansBody() else { return nil }
        let makeId: () -> String = { UUID().uuidString.lowercased() }
        if let planId { return WorkoutTemplate.fromPlan(plansSnapshot: raw, planId: planId, makeId: makeId) }
        return WorkoutTemplate.today(plansSnapshot: raw, makeId: makeId)
    }

    /// Exercises the phone listed as recent, for "+ Add exercise".
    var recentExercises: [(name: String, kind: String)] {
        guard let raw = plansBody(), let items = raw["recent_exercises"] as? [[String: Any]] else { return [] }
        return items.compactMap { item in
            guard let name = item["name"] as? String, let kind = item["kind"] as? String else { return nil }
            return (name, kind)
        }
    }

    func startWorkout(_ template: WorkoutTemplate) async {
        guard let journal, let account = boundAccount, canStart, !isStarting else { return }
        activityTerminal = nil
        isStarting = true
        defer { isStarting = false }
        // A discard in progress still holds the previous HealthKit session.
        await endingTask?.value
        _ = await recorder.requestAuthorization()
        guard
            let controller = try? WorkoutController.start(
                template: template, journal: journal, accountKey: account.accountKey, unit: account.unit,
                deviceId: deviceId, clock: Date.init, timeZone: TimeZone.current.identifier,
                makeId: { UUID().uuidString.lowercased() })
        else { return }
        workout = controller
        summary = nil
        extraRejections = []
        // HealthKit failures are ignored: the workout still records, without
        // heart rate and without a saved HKWorkout.
        try? await recorder.begin(workoutId: controller.workoutId, at: controller.startedAt)
        didAct()
    }

    // MARK: Private local activity routes

    private func protectedRouteArchive() throws -> WatchRouteArchive {
        if let routeArchive { return routeArchive }
        guard var directory = routeDirectory, let journal else { throw WatchRouteArchive.ArchiveError.missing }
        let files = FileManager.default
        let protection = FileProtectionType.completeUntilFirstUserAuthentication
        try files.createDirectory(at: directory, withIntermediateDirectories: true,
                                  attributes: [.protectionKey: protection])
        try files.setAttributes([.protectionKey: protection], ofItemAtPath: directory.path)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        guard try directory.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true
        else { throw WatchRouteArchive.ArchiveError.invalid }
        let url = directory.appendingPathComponent("routes.sqlite")
        if !files.fileExists(atPath: url.path) {
            try Data().write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
        try files.setAttributes([.protectionKey: protection], ofItemAtPath: url.path)
        let attributes = try files.attributesOfItem(atPath: url.path)
        guard (attributes[.protectionKey] as? String) == protection.rawValue ||
              (attributes[.protectionKey] as? FileProtectionType) == protection
        else { throw WatchRouteArchive.ArchiveError.invalid }
        let archive = try WatchRouteArchive(url: url, boundAccount: { try journal.binding()?.accountKey })
        routeArchive = archive
        return archive
    }

    /// Retry a durable cleanup before any read/write or account-clear ACK.
    /// If private storage is unavailable the route path fails closed.
    @discardableResult
    private func processRouteCleanups() -> Bool {
        guard let journal else { return false }
        do {
            let jobs = try journal.routeAccountCleanups()
            if jobs.isEmpty { return true }
            let archive = try protectedRouteArchive()
            for job in jobs {
                link?.cancelBackgroundRoutes()
                link?.cancelRouteFiles()
                if let directory = routeDirectory { link?.cleanOrphanRouteStaging(directory:directory) }
                try archive.clearAccount(job.accountKey, wipe: job.wipe)
                try journal.finishRouteAccountCleanup(accountKey: job.accountKey, wipe: job.wipe)
            }
            return true
        } catch { return false }
    }

    private func startLocalRoute(_ state: ActivitySession) {
        guard !state.indoor, state.phase == .active, boundAccount?.accountKey == state.accountKey,
              processRouteCleanups() else { return }
        do {
            let archive = try protectedRouteArchive()
            try archive.begin(accountKey: state.accountKey, workoutId: state.id,
                              kind: state.kind.rawValue, startedAtMs: state.startedAtMs)
            lastRouteLocation = nil
            recorder.startRouteCapture()
        } catch {
            activityError = "Private route storage unavailable. Activity can continue."
        }
    }

    private func stopLocalRoute() {
        recorder.stopRouteCapture()
        lastRouteLocation = nil
    }

    private func recordRouteLocations(_ locations: [CLLocation]) {
        guard let state = activity, state.phase == .active, !state.indoor,
              boundAccount?.accountKey == state.accountKey, processRouteCleanups(),
              let archive = routeArchive else { return }
        for location in locations.prefix(256) {
            let coordinate = location.coordinate
            let accuracy = location.horizontalAccuracy
            let ms = Int64((location.timestamp.timeIntervalSince1970 * 1000).rounded(.down))
            guard CLLocationCoordinate2DIsValid(coordinate), accuracy.isFinite,
                  (0...25).contains(accuracy), ms >= state.startedAtMs, ms <= activityNow(),
                  (ms-state.startedAtMs)/100 <= Int64(ActivityRoutePacket.maxElapsedDeciseconds)
            else { continue }
            var startsSegment = lastRouteLocation == nil
            if let previous = lastRouteLocation {
                let delta = location.timestamp.timeIntervalSince(previous.timestamp)
                guard delta >= 1 else { continue }
                let distance = location.distance(from: previous)
                guard distance.isFinite else { continue }
                // No distance is added to the native summary. Break gaps and
                // implausible jumps rather than drawing an invented chord.
                let maxSpeed: Double = state.kind == .cycle ? 30 : state.kind == .run ? 12 : 4
                startsSegment = delta > 30 || distance / delta > maxSpeed
                if !startsSegment && distance < 3 { continue }
            }
            let point = ActivityRoutePacket.Point(
                latitudeE7: Int32((coordinate.latitude * 1e7).rounded()),
                longitudeE7: Int32((coordinate.longitude * 1e7).rounded()),
                elapsedDeciseconds: Int32((ms-state.startedAtMs)/100),
                accuracyDm: Int32((accuracy*10).rounded()))
            do {
                try archive.append(accountKey: state.accountKey, workoutId: state.id,
                                   points: [point], startsSegment: startsSegment)
                lastRouteLocation = location
            } catch WatchRouteArchive.ArchiveError.invalid {
                // Cached or repeated samples after restore are harmless.
                continue
            } catch {
                stopLocalRoute()
                activityError = "Route storage stopped. Workout summary is unaffected."
                return
            }
        }
    }

    private func settleLocalRoute(_ state: ActivitySession) {
        guard !state.indoor, let end = state.endedAtMs, processRouteCleanups() else { return }
        try? protectedRouteArchive().finish(accountKey: state.accountKey, workoutId: state.id, completedAtMs: end)
    }

    var routeHistory: [WatchRouteArchive.Entry] {
        guard let key = boundAccount?.accountKey, processRouteCleanups() else { return [] }
        return (try? protectedRouteArchive().entries(accountKey: key)) ?? []
    }

    func routePreview(_ id: String) -> [[ActivityRoutePacket.Point]] {
        guard let key = boundAccount?.accountKey, processRouteCleanups() else { return [] }
        return (try? protectedRouteArchive().segments(accountKey: key, workoutId: id)) ?? []
    }

    // MARK: Paired route exchange (disabled until a current phone opts in)

    private func resetRoutePeer() {
        routeEpoch = nil
        routePeerAccount = nil
        routePeerEnabled = false
        routeManifests.removeAll()
        link?.cancelRouteFiles()
        // The live epoch must not delete independent background staging.
        // Each transfer's finish/cancel callback owns its temporary file.
    }

    private func acceptsRoute(_ wire: RouteWire) -> Bool {
        boundAccount?.accountKey == wire.accountKey &&
            routePeerAccount == wire.accountKey && routeEpoch == wire.epoch &&
            routePeerEnabled && Date().timeIntervalSince(routePeerSeen) < 180 &&
            processRouteCleanups()
    }

    func receiveRouteControl(_ json: String) {
        guard let wire = try? RouteWire(json:json),
              boundAccount?.accountKey == wire.accountKey, processRouteCleanups()
        else { return }
        if wire.type == "hello" {
            guard let sent = wire.sentAtMs, sent > routePeerSentAtMs,
                  abs(Double(sent)/1000 - Date().timeIntervalSince1970) <= 180
            else { return }
            if routeEpoch != wire.epoch || routePeerAccount != wire.accountKey || wire.enabled != true {
                resetRoutePeer()
            }
            routeEpoch = wire.epoch
            routePeerAccount = wire.accountKey
            routePeerEnabled = wire.enabled == true
            routePeerSeen = Date()
            routePeerSentAtMs = sent
            return
        }
        guard routeEpoch == wire.epoch, routePeerAccount == wire.accountKey,
              Date().timeIntervalSince(routePeerSeen) < 180,
              let archive = try? protectedRouteArchive()
        else { return }
        if wire.type == "delete" {
            // Deletions continue even while the independent route-copy switch
            // is off. The phone's durable workout tombstone is authoritative.
            do {
                try archive.delete(accountKey:wire.accountKey,workoutId:wire.workoutId)
                routeManifests = routeManifests.filter { $0.value.workoutId != wire.workoutId }
                if let ack = try? wire.json(type:"deleted") { link?.sendRouteControl(ack) }
                revision += 1
            } catch { }
            return
        }
        guard acceptsRoute(wire) else { return }
        if wire.type == "manifest" {
            // Current phone manifest was derived from an existing completed
            // outdoor workout; it is the sole authorization for a file.
            if routeManifests.count >= 128 { routeManifests.removeAll() }
            routeManifests[wire.transferId] = wire
            let local = (try? archive.entries(accountKey:wire.accountKey))?.first { $0.id == wire.workoutId }
            if let local {
                guard local.startedAtMs == wire.start, local.completedAtMs == wire.end,
                      local.kind == wire.kind,
                      let segments = try? archive.segments(accountKey:wire.accountKey,workoutId:wire.workoutId),
                      let packet = try? ActivityRoutePacket.encode(segments)
                else { return }
                let digest = ActivityRoutePacket.digest(packet)
                if wire.digest == digest && wire.size == packet.count {
                    do {
                        try archive.markDelivered(accountKey:wire.accountKey,workoutId:wire.workoutId,sha256:digest)
                        if let receipt = try? wire.json(type:"receipt",packet:packet) { link?.sendRouteControl(receipt) }
                    } catch { }
                } else if wire.digest == nil, let directory = routeDirectory,
                          let metadata = try? wire.json(type:"file",packet:packet) {
                    link?.sendRouteFile(metadata,packet:packet,directory:directory)
                }
                // A conflicting route is never overwritten.
            } else if wire.digest != nil, let request = try? wire.json(type:"request") {
                link?.sendRouteControl(request)
            }
        } else if wire.type == "receipt",
                  let expected = routeManifests[wire.transferId], wire.sameWorkout(expected),
                  let hash = wire.digest {
            // A receipt is independent of the workout ACK.
            try? archive.markDelivered(accountKey:wire.accountKey,workoutId:wire.workoutId,sha256:hash)
            revision += 1
        }
    }

    func receiveRouteFile(_ json: String, packet: Data) {
        guard let wire = try? RouteWire(json:json), wire.type == "file", acceptsRoute(wire),
              let expected = routeManifests[wire.transferId], wire.sameWorkout(expected),
              expected.digest == wire.digest, expected.size == wire.size,
              let archive = try? protectedRouteArchive()
        else { return }
        do {
            try archive.importReplica(wire,packet:packet)
            // Atomic archive commit above is the durable receiver receipt.
            if let receipt = try? wire.json(type:"receipt") { link?.sendRouteControl(receipt) }
            revision += 1
        } catch { }
    }

    // MARK: Background route delivery (independent of live manifests)

    func receiveBackgroundRouteControl(_ json: String) {
        guard let wire = try? RouteWire(json:json), boundAccount?.accountKey == wire.accountKey,
              processRouteCleanups(), let archive = try? protectedRouteArchive()
        else { return }
        if wire.type == "hello" {
            let old = try? archive.backgroundGrant(accountKey:wire.accountKey)
            guard (try? archive.saveBackgroundGrant(wire)) == true else { return }
            if old?.epoch != wire.epoch || wire.enabled != true { link?.cancelBackgroundRoutes() }
            sendQueued()
            return
        }
        guard let grant = try? archive.backgroundGrant(accountKey:wire.accountKey), grant.epoch == wire.epoch else { return }
        if wire.type == "delete" {
            do {
                try archive.delete(accountKey:wire.accountKey,workoutId:wire.workoutId)
                if let ack = try? wire.json(type:"deleted") { link?.sendBackgroundControl(ack) }
                revision += 1
            } catch { }
            return
        }
        guard grant.enabled == true else { return }
        if wire.type == "receipt", let digest = wire.digest {
            try? archive.markDelivered(accountKey:wire.accountKey,workoutId:wire.workoutId,sha256:digest)
            revision += 1
        } else if wire.type == "manifest", wire.digest == nil,
                  let entry = (try? archive.entries(accountKey:wire.accountKey))?.first(where: { $0.id == wire.workoutId }),
                  entry.startedAtMs == wire.start, entry.completedAtMs == wire.end, entry.kind == wire.kind {
            queueBackgroundRoute(entry, grant:grant, origin:wire.origin ?? "beyondrep_watch")
        }
    }

    func receiveBackgroundRouteFile(_ json: String, packet: Data) {
        guard let wire = try? RouteWire(json:json), wire.type == "file",
              boundAccount?.accountKey == wire.accountKey, processRouteCleanups(),
              let archive = try? protectedRouteArchive(),
              let grant = try? archive.backgroundGrant(accountKey:wire.accountKey),
              grant.enabled == true, grant.epoch == wire.epoch else { return }
        // The authenticated phone's completed-workout descriptor is
        // authoritative for phone-origin replicas. A conflicting local
        // watch-owned workout must never be replaced.
        if wire.origin == "beyondrep_watch",
           let local = (try? journal?.completedActivities(accountKey:wire.accountKey))?.first(where: { $0.id == wire.workoutId }) {
            guard !local.indoor, local.startedAtMs == wire.start,
                  local.endedAtMs == wire.end, local.kind.rawValue == wire.kind else { return }
        }
        do {
            try archive.importReplica(wire,packet:packet)
            if let receipt = try? wire.json(type:"receipt") { link?.sendBackgroundControl(receipt) }
            revision += 1
        } catch { }
    }

    private func queueBackgroundRoute(_ entry: WatchRouteArchive.Entry, grant: RouteWire, origin: String) {
        guard let archive = routeArchive, let directory = routeDirectory else { return }
        let now = activityNow()
        let device = WKInterfaceDevice.current()
        let wasEnabled = device.isBatteryMonitoringEnabled
        device.isBatteryMonitoringEnabled = true
        let charging = device.batteryState == .charging || device.batteryState == .full
        device.isBatteryMonitoringEnabled = wasEnabled
        // Newly completed work is queued immediately. Historical backfill
        // waits for charging; unavailable battery state fails closed for it.
        guard now - entry.completedAtMs <= 86_400_000 || charging,
              (try? archive.backgroundRetryAllowed(accountKey:grant.accountKey,workoutId:entry.id,epoch:grant.epoch,nowMs:now)) == true,
              let segments = try? archive.segments(accountKey:grant.accountKey,workoutId:entry.id),
              let packet = try? ActivityRoutePacket.encode(segments) else { return }
        let raw: [String:Any] = ["v":1,"type":"file","account_key":grant.accountKey,
            "epoch":grant.epoch,"transfer_id":UUID().uuidString.lowercased(),"workout_id":entry.id,
            "origin":origin,"kind":entry.kind,"start_ms":entry.startedAtMs,"end_ms":entry.completedAtMs,
            "sha256":ActivityRoutePacket.digest(packet),"size":packet.count]
        guard let data = try? JSONSerialization.data(withJSONObject:raw),
              link?.sendBackgroundFile(String(decoding:data,as:UTF8.self),packet:packet,directory:directory) == true else { return }
        try? archive.markBackgroundAttempt(accountKey:grant.accountKey,workoutId:entry.id,epoch:grant.epoch,nowMs:now)
    }

    private func queueCompletedBackgroundRoutes() {
        guard let key = boundAccount?.accountKey, processRouteCleanups(),
              let archive = try? protectedRouteArchive(),
              let grant = try? archive.backgroundGrant(accountKey:key), grant.enabled == true,
              let entries = try? archive.entries(accountKey:key),
              let completed = try? journal?.completedActivities(accountKey:key)
        else { return }
        if let directory = routeDirectory { link?.cleanOrphanRouteStaging(directory:directory) }
        let ids = Set(completed.filter { !$0.indoor }.map { $0.id })
        for entry in entries.filter({ !$0.delivered && ids.contains($0.id) }).prefix(4) {
            queueBackgroundRoute(entry,grant:grant,origin:"beyondrep_watch")
        }
    }

    // MARK: Standalone activities

    private func activityNow() -> Int64 {
        Int64((Date().timeIntervalSince1970 * 1000).rounded(.down))
    }

    private func activityDate(_ ms: Int64) -> Date {
        Date(timeIntervalSince1970: Double(ms) / 1000)
    }

    private func activityMessage(_ state: ActivitySession) -> WatchMessage? {
        guard let journal else { return nil }
        let log = (try? journal.commandLog(sessionId: state.id)) ?? []
        let now = max(activityNow(), activityLastSentMs + 1)
        activityLastSentMs = now
        return try? state.liveMessage(atMs: now, messageId: UUID().uuidString.lowercased(),
            appliedCommandIds: log.filter { $0.result == "applied" }.map { $0.commandId },
            rejectedCommands: log.filter { $0.result == "rejected" }.map {
                SessionStateBuilder.Rejection(commandId: $0.commandId, reason: $0.reason ?? "not_allowed")
            })
    }

    func startActivity(kind: ActivitySession.Kind, indoor: Bool) async {
        guard let journal, let account = boundAccount, canStart, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        await endingTask?.value
        _ = await recorder.requestAuthorization()
        guard boundAccount?.accountKey == account.accountKey, canStart else { return }
        let now = activityNow()
        do {
            let state = try ActivitySession(id: UUID().uuidString.lowercased(), accountKey: account.accountKey,
                kind: kind, indoor: indoor, startedAtMs: now,
                offsetMinutes: TimeZone.current.secondsFromGMT(for: activityDate(now)) / 60,
                completionMessageId: UUID().uuidString.lowercased())
            try journal.startActivity(state)
            activityTerminal = nil
            activityLastSentMs = 0
            activity = state
            activityError = nil
            let configuration = HKWorkoutConfiguration()
            switch kind {
            case .walk: configuration.activityType = .walking
            case .run: configuration.activityType = .running
            case .cycle: configuration.activityType = .cycling
            case .hike: configuration.activityType = .hiking
            }
            configuration.locationType = indoor ? .indoor : .outdoor
            do {
                try await recorder.begin(workoutId: state.id, at: activityDate(now), configuration: configuration)
            } catch {
                recorder.discard()
            }
            guard activity?.id == state.id, boundAccount?.accountKey == account.accountKey else {
                stopLocalRoute()
                recorder.discard()
                return
            }
            startLocalRoute(state)
            activityChanged()
        } catch {
            activityError = "Could not start activity."
        }
    }

    private func checkpointActivity() {
        guard let journal, var state = activity, state.phase == .active,
            state.accountKey == boundAccount?.accountKey else { return }
        let before = state.revision
        let distance = recorder.activityDistanceMeters
        do {
            try state.checkpoint(atMs: max(activityNow(), state.lastAtMs), distanceMeters: distance,
                source: distance == nil ? nil : .platformMeasured)
            try journal.updateActivity(state, expectedRevision: before)
            activity = state
        } catch {
            activityError = "Activity checkpoint not saved. Try again."
        }
    }

    private func activityChanged() {
        revision += 1
        broadcastLiveState()
        updateActivityHeartbeat()
    }

    private func updateActivityHeartbeat() {
        let cadence: UInt64? = activity.flatMap {
            $0.phase == .active ? 15 : $0.phase == .paused ? 30 : nil
        }
        guard cadence != activityCadence else { return }
        activityHeartbeat?.cancel()
        activityHeartbeat = nil
        activityCadence = cadence
        guard let cadence else { return }
        activityHeartbeat = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: cadence * 1_000_000_000)
                guard !Task.isCancelled, let self else { return }
                self.checkpointActivity()
                await self.recorder.retryMirroringIfNeeded()
                guard !Task.isCancelled else { return }
                self.broadcastLiveState()
            }
        }
    }

    func activityAction(_ command: String) {
        guard let state = activity, !isStarting else { return }
        handleActivityCommand(SessionCommand(sessionId: state.id,
            commandId: UUID().uuidString.lowercased(), command: command), accountKey: state.accountKey)
    }

    private func handleActivityCommand(_ command: SessionCommand, accountKey: String) {
        guard let journal, let previous = activity, previous.accountKey == accountKey,
            boundAccount?.accountKey == accountKey, !isStarting, finishingActivityId == nil else { return }
        if command.command == "pause" || command.command == "finish" { checkpointActivity() }
        do {
            let next = try journal.applyActivityCommand(command, accountKey: accountKey,
                atMs: max(activityNow(), activity?.lastAtMs ?? previous.lastAtMs))
            activity = next
            activityError = nil
            if next.phase != previous.phase {
                switch next.phase {
                case .paused:
                    stopLocalRoute()
                    recorder.pause()
                case .active:
                    recorder.resume()
                    startLocalRoute(next)
                case .finishing:
                    stopLocalRoute()
                    finishingActivityId = next.id
                    Task { await completeActivityFinish(next, recovering: false) }
                case .discarded:
                    stopLocalRoute()
                    if !next.indoor, processRouteCleanups() {
                        try? protectedRouteArchive().delete(accountKey: next.accountKey, workoutId: next.id)
                    }
                    activityTerminal = next
                    activity = nil
                    let ended = activityMessage(next)
                    let preceding = endingTask
                    endingTask = Task { [weak self] in
                        await preceding?.value
                        if let ended { await self?.liveLink.sendEnded(ended) }
                        self?.recorder.discard()
                    }
                case .completed: break
                }
            }
            activityChanged()
        } catch {
            activityError = "Could not save activity change. Try again."
        }
    }

    private func completeActivityFinish(_ state: ActivitySession, recovering: Bool) async {
        defer { finishingActivityId = nil }
        guard let journal, boundAccount?.accountKey == state.accountKey else { return }
        let end = activityDate(state.endedAtMs ?? state.lastAtMs)
        var uuid: String?
        if recovering {
            switch await recorder.savedWorkout(workoutId: state.id) {
            case .found(let found): uuid = found
            case .failed:
                activityError = "Health save status unavailable. Retry."
                return
            case .notFound:
                if await recorder.recover(workoutId: state.id, mirror: false) {
                    guard recorder.matchesActivity(kind: state.kind.rawValue, indoor: state.indoor) else {
                        recorder.discard()
                        activityError = "Recovered workout type does not match."
                        return
                    }
                    uuid = await recorder.finish(at: end)
                }
            }
        } else {
            uuid = await recorder.finish(at: end)
        }
        guard boundAccount?.accountKey == state.accountKey else { return }
        do {
            _ = try journal.completeActivity(state, healthkitWorkoutUuid: uuid)
            settleLocalRoute(state)
            activityTerminal = try journal.completedActivities(accountKey: state.accountKey).first { $0.id == state.id }
            activity = nil
            activityError = nil
            sendQueued()
            activityChanged()
        } catch {
            activityError = "Activity completion not saved. Retry."
        }
    }

    func retryActivityFinish() {
        guard let state = activity, state.phase == .finishing, finishingActivityId == nil else { return }
        finishingActivityId = state.id
        Task { await completeActivityFinish(state, recovering: true) }
    }

    /// Runs one controller action. A failed commit leaves the screen as it
    /// was: nothing is shown as done before it is stored. Returns whether the
    /// action committed.
    @discardableResult
    func act(_ action: (WorkoutController) throws -> Void) -> Bool {
        guard let workout else { return false }
        let committed = (try? action(workout)) != nil
        didAct()
        return committed
    }

    /// HealthKit changes only after the journal commit succeeded.
    func pauseOrResume() {
        guard let workout else { return }
        if workout.status == "paused" {
            if act({ try $0.resume() }) { recorder.resume() }
        } else {
            if act({ try $0.pause() }) { recorder.pause() }
        }
    }

    /// Save: record the finish, save the one HKWorkout, queue the completed
    /// workout, send it, and show the summary.
    func finishWorkout() async {
        guard let controller = workout, controller.canSave else { return }
        do { try controller.markCompleted() } catch { return }
        await completeFinish(controller)
    }

    /// After `workout_completed` is committed (by a tap or by the iPhone's
    /// `finish`): tell the iPhone the workout ended while the mirrored session
    /// still exists, then save the one HKWorkout, queue the completed workout
    /// and show the summary.
    private func completeFinish(_ controller: WorkoutController) async {
        if let ended = liveStateMessage(for: controller) { await liveLink.sendEnded(ended) }
        let uuid = await recorder.finish(at: Date())
        try? controller.queueCompleted(healthkitWorkoutUuid: uuid)
        let elapsed = Date().timeIntervalSince(controller.startedAt)
        summary = WorkoutSummary(
            name: controller.template.name, elapsed: elapsed, sets: controller.state.completedSets,
            averageHeartRate: recorder.averageHeartRate, sessionId: controller.sessionId)
        sendQueued()
        didAct()
    }

    /// Commit first: if the journal write fails the workout and HealthKit stay as they were.
    func discardWorkout() {
        guard let controller = workout, act({ try $0.discard() }) else { return }
        wrapUpDiscard(controller)
        didAct()
    }

    /// After `workout_abandoned` is committed (by a tap or by the iPhone's
    /// `discard`): the iPhone gets the ended state while the mirrored session
    /// still exists, then HealthKit drops what it collected.
    private func wrapUpDiscard(_ controller: WorkoutController) {
        let ended = liveStateMessage(for: controller)
        workout = nil
        let previous = endingTask
        endingTask = Task { [weak self] in
            await previous?.value
            if let ended { await self?.liveLink.sendEnded(ended) }
            self?.recorder.discard()
        }
    }

    func dismissSummary() {
        summary = nil
        workout = nil
        didAct()
    }

    /// The status line of the summary. "Saved to iPhone" only after the
    /// phone's ack; reachable is not the same as stored.
    var summaryStatus: String {
        guard let summary else { return "" }
        let state = try? journal?.delivery(sessionId: summary.sessionId)
        if state == "delivered" { return "Saved to iPhone" }
        return isPhoneReachable
            ? "Saved on watch \u{00B7} sent to iPhone" : "Saved on watch \u{00B7} waiting for iPhone"
    }

    /// Restores a running workout of the bound account after a relaunch,
    /// queues every finished-but-unqueued workout of any account, then sends
    /// what waits. Restoring an active session of another account is not done.
    func restoreWorkout() async {
        let task = restoreTask ?? Task { await self.performRestore() }
        restoreTask = task
        await task.value
        restoreTask = nil
    }

    private func performRestore() async {
        guard let journal else { return }
        if let account = boundAccount, workout == nil, follower == nil, activity == nil {
            // Reconcile a crash after summary commit but before route finalization.
            for completed in (try? journal.completedActivities(accountKey: account.accountKey)) ?? [] {
                settleLocalRoute(completed)
            }
            if let restored = try? journal.activeActivity(accountKey: account.accountKey) {
                activity = restored
                if await recorder.recover(workoutId: restored.id) {
                    if recorder.matchesActivity(kind: restored.kind.rawValue, indoor: restored.indoor) {
                        if restored.phase == .paused { recorder.pause() }
                    } else {
                        recorder.discard()
                    }
                }
                if restored.phase == .active { startLocalRoute(restored) }
                activityChanged()
                return
            }
            if let pending = (try? journal.pendingActivityFinishes(accountKey: account.accountKey))?.first {
                activity = pending
                finishingActivityId = pending.id
                await completeActivityFinish(pending, recovering: true)
                return
            }
        }
        if activity != nil || finishingActivityId != nil { return }
        if let account = boundAccount, workout == nil,
            let restored = try? WorkoutController.restore(
                journal: journal, accountKey: account.accountKey, unit: account.unit, deviceId: deviceId,
                clock: Date.init, timeZone: TimeZone.current.identifier)
        {
            workout = restored
            _ = await recorder.recover(workoutId: restored.workoutId)
        }
        if workout == nil { await restoreFollower() }
        var unresolvedPendingFinish = boundAccount == nil
        for pending in (try? WorkoutController.pendingFinishAllAccounts(journal: journal)) ?? [] {
            var uuid: String?
            if let workoutId = try? journal.events(sessionId: pending.sessionId).first?.header.workoutId {
                // The HKWorkout may already be saved; never save a second one.
                switch await recorder.savedWorkout(workoutId: workoutId) {
                case .found(let found):
                    uuid = found
                case .failed:
                    // Do not queue without a UUID: the next launch retries.
                    unresolvedPendingFinish = true
                    continue
                case .notFound:
                    // Another running session owns the recovered HealthKit session.
                    if workout != nil || follower != nil { continue }
                    // Only finished here, so the iPhone has nothing to follow.
                    if await recorder.recover(workoutId: workoutId, mirror: false) {
                        let end = try? WorkoutController.completedAt(sessionId: pending.sessionId, journal: journal)
                        uuid = await recorder.finish(at: end ?? Date())
                    }
                }
            }
            try? WorkoutController.queuePendingFinish(
                sessionId: pending.sessionId, journal: journal, accountKey: pending.accountKey,
                healthkitWorkoutUuid: uuid, makeId: { UUID().uuidString.lowercased() }, clock: Date.init)
        }
        // A HealthKit session no journal session explains (the app died after a
        // discard committed) would run for hours: end it.
        if OrphanSessionPolicy.shouldDiscard(
            restoredSession: workout != nil || follower != nil, unresolvedPendingFinish: unresolvedPendingFinish)
        {
            _ = await recorder.discardOrphanedSession()
        }
        sendQueued()
        didAct()
    }

    /// Sends each queued completed workout of the bound account that is not
    /// already in flight. A workout of another account stays queued: it is
    /// never sent under this account and never deleted.
    func sendQueued() {
        guard let journal, let account = boundAccount else { return }
        let outstanding = link?.outstandingIds() ?? []
        for message in (try? journal.pendingCompleted(limit: 20)) ?? []
        where message.accountKey == account.accountKey && !outstanding.contains(message.messageId.lowercased()) {
            link?.send(completed: message)
        }
        // A link is resent until the phone acks it (the ack removes it).
        for message in (try? journal.pendingLinks(limit: 20)) ?? []
        where message.accountKey == account.accountKey && !outstanding.contains(message.messageId.lowercased()) {
            link?.send(completed: message)
        }
        queueCompletedBackgroundRoutes()
    }

    private func didAct() {
        revision += 1
        publishComplications()
        broadcastLiveState()
        updateLiveHeartbeat()
        let deadline = workout?.restDeadline
        if deadline != observedDeadline {
            observedDeadline = deadline
            if let deadline { restTotalSeconds = max(1, deadline.timeIntervalSinceNow) }
            scheduleRestHaptic(deadline)
        }
    }

    /// A light tap 10 s before the rest ends and the stronger buzz at the end,
    /// each fired once, scheduled from the deadline itself so they also fire
    /// with the screen off (the workout session keeps the app running).
    /// Serves the watch's own workout and a followed phone workout.
    private func scheduleRestHaptic(_ deadline: Date?) {
        restHapticTask?.cancel()
        if deadline == nil { firedPulses.removeAll() }
        let pulses = RestPulsePlan.pulses(deadline: deadline, now: Date()).filter { pulse in
            switch pulse {
            case .warning(let at), .end(let at): return !firedPulses.contains(at)
            }
        }
        guard !pulses.isEmpty else { return }
        restHapticTask = Task { [weak self] in
            for pulse in pulses {
                let at: Date
                let haptic: WKHapticType
                switch pulse {
                case .warning(let date): at = date; haptic = .click
                case .end(let date): at = date; haptic = .stop
                }
                let seconds = at.timeIntervalSinceNow
                if seconds > 0 { try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }
                if Task.isCancelled { return }
                WKInterfaceDevice.current().play(haptic)
                self?.firedPulses.insert(at)
                self?.revision += 1
            }
        }
    }

    /// Follows the phone's rest: no pulses while the phone workout is paused.
    private func scheduleFollowerRestHaptic() {
        guard let state = follower?.state, !state.isPaused else {
            restHapticTask?.cancel()
            return
        }
        scheduleRestHaptic(state.restDeadline)
    }

    #if DEBUG
    /// Previews only: shows a workout or summary without HealthKit.
    func attachPreview(workout: WorkoutController?, summary: WorkoutSummary? = nil) {
        self.workout = workout
        self.summary = summary
        revision += 1
    }
    #endif

    /// Complication timeline entries are built in the zone of the time they
    /// were made, so a new zone (a flight) rebuilds them and the midnight
    /// refresh moves to the new local midnight.
    private func observeTimeZone() {
        timeZoneObserver = NotificationCenter.default.addObserver(
            forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.timeZoneDidChange() }
        }
    }

    /// `refresh()` ends in `publishComplications`, which reloads every
    /// timeline once for the flag and records each kind as reloaded now (no
    /// second reload here, and no empty gate that would let every kind
    /// reload again on the next background wake).
    private func timeZoneDidChange() {
        scheduleMidnightRefresh()
        reloadEveryKindOnPublish = true
        refresh()
    }

    /// Health values are for one local date, so the glance is recomputed when
    /// the date changes even if the app stays open.
    private func scheduleMidnightRefresh() {
        midnightTask?.cancel()
        midnightTask = Task { [weak self] in
            while !Task.isCancelled {
                let calendar = Calendar.current
                guard let midnight = calendar.nextDate(
                    after: Date(), matching: DateComponents(hour: 0, minute: 0, second: 1),
                    matchingPolicy: .nextTime)
                else { return }
                let seconds = max(1, midnight.timeIntervalSinceNow)
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                if Task.isCancelled { return }
                // Yesterday's values must not show on the new day while the
                // read is in flight.
                self?.held = nil
                self?.heldWeek = nil
                self?.weekReadAt = nil
                self?.refresh()
                await self?.refreshWatchHealth()
            }
        }
    }
}

/// What the summary screen shows after Save. No health values beyond the
/// average heart rate the watch itself measured; none of it is sent.
struct WorkoutSummary: Equatable {
    let name: String
    let elapsed: TimeInterval
    let sets: Int
    let averageHeartRate: Int?
    let sessionId: String
}
