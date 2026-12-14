import XCTest
@testable import BeyondRepWatchCore

/// watchOS gives each widget kind a daily budget of background reloads (reloads while the app
/// is in the foreground are free). The gate spaces background reloads per kind, lets a value
/// that appears on a face showing none through at once, and catches up a skipped reload on a
/// later run.
final class ComplicationReloadGateTests: XCTestCase {
    private let newYork = TimeZone(identifier: "America/New_York")!
    private let now = WatchTimestamp.date("2026-12-12T12:00:00Z")!
    private let noValues: [WatchWidgetKind: Bool] = [:]

    private func minutes(_ count: Double) -> TimeInterval { count * 60 }

    private func gate(_ kinds: [WatchWidgetKind: ComplicationReloadGate.KindState]) -> ComplicationReloadGate {
        ComplicationReloadGate(kinds: Dictionary(uniqueKeysWithValues: kinds.map { ($0.key.rawValue, $0.value) }))
    }

    private func reloaded(_ at: Date, showing: Bool? = nil) -> ComplicationReloadGate.KindState {
        ComplicationReloadGate.KindState(lastReloadAt: at, pending: false, faceShowsValue: showing)
    }

    // MARK: The gate

    func testTheBackgroundIntervalIsFortyMinutes() {
        XCTAssertEqual(ComplicationReloadGate.minBackgroundInterval, 40 * 60)
        // 36 background reloads per kind a day at most, under the budget's low end (about 40).
        XCTAssertEqual(Int(24 * 60 * 60 / ComplicationReloadGate.minBackgroundInterval), 36)
    }

    func testAnEmptyGateHasNothingPending() {
        let empty = ComplicationReloadGate()
        for kind in WatchWidgetKind.allCases {
            XCTAssertEqual(
                empty.state(kind),
                ComplicationReloadGate.KindState(lastReloadAt: nil, pending: false, faceShowsValue: nil))
        }
        let (reload, next) = empty.decide(changed: [], urgent: [], shows: noValues, now: now, foreground: false)
        XCTAssertEqual(reload, [])
        XCTAssertEqual(next, empty)
    }

    func testAKindThatNeverReloadedReloadsInTheBackground() {
        let (reload, next) = ComplicationReloadGate()
            .decide(changed: [.steps], urgent: [], shows: noValues, now: now, foreground: false)
        XCTAssertEqual(reload, [.steps])
        XCTAssertEqual(next.state(.steps), reloaded(now))
        XCTAssertEqual(next.state(.sleep), ComplicationReloadGate.KindState(lastReloadAt: nil, pending: false))
    }

    func testABackgroundChangeSoonAfterTheLastReloadStaysPending() {
        let last = now.addingTimeInterval(-minutes(10))
        let (reload, next) = gate([.steps: reloaded(last, showing: true)])
            .decide(changed: [.steps], urgent: [], shows: [.steps: false], now: now, foreground: false)
        XCTAssertEqual(reload, [])
        XCTAssertEqual(
            next.state(.steps),
            ComplicationReloadGate.KindState(lastReloadAt: last, pending: true, faceShowsValue: true),
            "held back: the face still shows what it last reloaded")
    }

    func testABackgroundChangeFortyMinutesAfterTheLastReloadReloads() {
        let exactly = gate([.steps: reloaded(now.addingTimeInterval(-minutes(40)))])
            .decide(changed: [.steps], urgent: [], shows: noValues, now: now, foreground: false)
        XCTAssertEqual(exactly.reload, [.steps])
        XCTAssertEqual(exactly.next.state(.steps), reloaded(now))
        let justBefore = gate([.steps: reloaded(now.addingTimeInterval(-minutes(40) + 1))])
            .decide(changed: [.steps], urgent: [], shows: noValues, now: now, foreground: false)
        XCTAssertEqual(justBefore.reload, [])
        let thirty = gate([.steps: reloaded(now.addingTimeInterval(-minutes(30)))])
            .decide(changed: [.steps], urgent: [], shows: noValues, now: now, foreground: false)
        XCTAssertEqual(thirty.reload, [])
    }

    func testEachReloadRecordsWhetherTheFaceShowsAValue() {
        let (reload, next) = ComplicationReloadGate()
            .decide(
                changed: [.sleep, .steps, .hrv], urgent: [], shows: [.sleep: false, .steps: true], now: now,
                foreground: true)
        XCTAssertEqual(reload, [.sleep, .hrv, .steps])
        XCTAssertEqual(next.state(.sleep), reloaded(now, showing: false))
        XCTAssertEqual(next.state(.steps), reloaded(now, showing: true))
        XCTAssertEqual(next.state(.hrv), reloaded(now, showing: nil), "not in the map: unknown")
    }

    func testTheForegroundReloadsEveryChangedKindAtOnce() {
        let last = now.addingTimeInterval(-minutes(1))
        let (reload, next) = gate([.steps: reloaded(last), .sleep: reloaded(last)])
            .decide(changed: [.steps, .sleep], urgent: [], shows: noValues, now: now, foreground: true)
        XCTAssertEqual(reload, [.sleep, .steps])
        XCTAssertEqual(next.state(.steps), reloaded(now))
        XCTAssertEqual(next.state(.sleep), reloaded(now))
    }

    func testTheForegroundCatchesUpKindsLeftPending() {
        let last = now.addingTimeInterval(-minutes(5))
        let pending = ComplicationReloadGate.KindState(lastReloadAt: last, pending: true)
        let (reload, next) = gate([.steps: pending, .hrv: reloaded(last)])
            .decide(changed: [], urgent: [], shows: noValues, now: now, foreground: true)
        XCTAssertEqual(reload, [.steps], "only pending kinds reload, even in the foreground")
        XCTAssertEqual(next.state(.steps), reloaded(now))
        XCTAssertEqual(next.state(.hrv), reloaded(last))
    }

    func testALaterBackgroundRunCatchesUpAPendingKind() {
        let last = now.addingTimeInterval(-minutes(10))
        let first = gate([.steps: reloaded(last)])
            .decide(changed: [.steps], urgent: [], shows: noValues, now: now, foreground: false)
        XCTAssertEqual(first.reload, [])
        // The 15-minute refresh wakes again; the file did not change, steps are still pending.
        let soon = first.next
            .decide(changed: [], urgent: [], shows: noValues, now: now.addingTimeInterval(minutes(15)), foreground: false)
        XCTAssertEqual(soon.reload, [])
        let later = now.addingTimeInterval(minutes(30))
        let caughtUp = soon.next.decide(changed: [], urgent: [], shows: [.steps: true], now: later, foreground: false)
        XCTAssertEqual(caughtUp.reload, [.steps])
        XCTAssertEqual(caughtUp.next.state(.steps), reloaded(later, showing: true))
        XCTAssertEqual(
            caughtUp.next.decide(changed: [], urgent: [], shows: noValues, now: later, foreground: false).reload, [])
    }

    func testAnUrgentKindPassesTheInterval() {
        let last = now.addingTimeInterval(-minutes(1))
        let (reload, next) = gate([.sleep: reloaded(last), .steps: reloaded(last)])
            .decide(changed: [.sleep, .steps], urgent: [.sleep], shows: noValues, now: now, foreground: false)
        XCTAssertEqual(reload, [.sleep])
        XCTAssertEqual(next.state(.sleep), reloaded(now))
        XCTAssertEqual(next.state(.steps), ComplicationReloadGate.KindState(lastReloadAt: last, pending: true))
    }

    func testAnUrgentKindThatIsNotPendingDoesNotReload() {
        let last = now.addingTimeInterval(-minutes(1))
        let (reload, next) = gate([.sleep: reloaded(last)])
            .decide(changed: [], urgent: [.sleep], shows: noValues, now: now, foreground: false)
        XCTAssertEqual(reload, [])
        XCTAssertEqual(next.state(.sleep), reloaded(last))
    }

    func testALastReloadInTheFutureCountsAsOldEnough() {
        // The clock was set back after the last reload.
        let (reload, next) = gate([.steps: reloaded(now.addingTimeInterval(minutes(60)))])
            .decide(changed: [.steps], urgent: [], shows: noValues, now: now, foreground: false)
        XCTAssertEqual(reload, [.steps])
        XCTAssertEqual(next.state(.steps), reloaded(now))
    }

    func testReloadsFollowTheContractOrder() {
        let (reload, _) = ComplicationReloadGate()
            .decide(changed: [.steps, .energy, .sleep], urgent: [], shows: noValues, now: now, foreground: false)
        XCTAssertEqual(reload, [.energy, .sleep, .steps])
        let (all, _) = ComplicationReloadGate()
            .decide(
                changed: WatchWidgetKind.allCases, urgent: WatchWidgetKind.allCases, shows: noValues, now: now,
                foreground: false)
        XCTAssertEqual(all, WatchWidgetKind.allCases)
    }

    func testEveryKindChangedAndUrgentStampsEveryKindAsReloadedNow() {
        // A time-zone change: the app passes every kind as changed and urgent, reloads them all
        // once, and the next wake does not reload them again.
        let last = now.addingTimeInterval(-minutes(2))
        let shows = ComplicationRefresh.showsValue(snapshot: snapshot(steps: 40), now: now, timeZone: newYork)
        let start = gate([
            .steps: ComplicationReloadGate.KindState(lastReloadAt: last, pending: true, faceShowsValue: false),
            .sleep: reloaded(last, showing: true),
        ])
        let (reload, next) = start.decide(
            changed: WatchWidgetKind.allCases, urgent: WatchWidgetKind.allCases, shows: shows, now: now,
            foreground: false)
        XCTAssertEqual(reload, WatchWidgetKind.allCases)
        for kind in WatchWidgetKind.allCases {
            XCTAssertEqual(next.state(kind), reloaded(now, showing: shows[kind]), kind.rawValue)
        }
        XCTAssertEqual(next.state(.steps).faceShowsValue, true)
        XCTAssertEqual(next.state(.sleep).faceShowsValue, false)
        let soon = now.addingTimeInterval(minutes(15))
        XCTAssertEqual(next.decide(changed: [.steps], urgent: [], shows: shows, now: soon, foreground: false).reload, [])
    }

    func testTheGateRoundTripsThroughJSON() throws {
        let original = gate([
            .steps: ComplicationReloadGate.KindState(lastReloadAt: now, pending: true, faceShowsValue: false),
            .sleep: reloaded(now.addingTimeInterval(-minutes(45)), showing: true),
            .hrv: reloaded(now),
        ])
        let data = try JSONEncoder().encode(original)
        XCTAssertEqual(try JSONDecoder().decode(ComplicationReloadGate.self, from: data), original)
    }

    // MARK: Which kinds may pass the interval

    /// Synthetic snapshot for Saturday 2026-12-12 07:00 in New York.
    private func snapshot(
        account: String = TestMessages.keyA, steps: Int? = nil, asleep: Int? = nil,
        session: ComplicationSnapshot.Session? = nil, at: String = "2026-12-12T12:00:00Z"
    ) -> ComplicationSnapshot {
        let body: [String: Any] = [
            "local_date": "2026-12-12", "as_of_utc": "2026-12-12T11:30:00Z",
            "readiness": ["score": 70, "band": "good"] as [String: Any],
        ]
        let watch = WatchHealth(localDate: "2026-12-12", asleepMinutes: asleep, steps: steps)
        return ComplicationSnapshot.make(
            accountKey: account, healthBody: body, plansBody: nil, watch: watch, session: session,
            now: WatchTimestamp.date(at)!, timeZone: newYork, uses24h: false)
    }

    /// A file written at `at` with only the watch's steps, for the day `at` falls on in New York.
    private func day(_ at: String, steps: Int?) -> ComplicationSnapshot {
        let written = WatchTimestamp.date(at)!
        let local = LocalDay.string(written, calendar: LocalDay.calendar(newYork))
        return ComplicationSnapshot.make(
            accountKey: TestMessages.keyA, healthBody: nil, plansBody: nil,
            watch: steps.map { WatchHealth(localDate: local, steps: $0) }, session: nil,
            now: written, timeZone: newYork, uses24h: false)
    }

    /// The gate after every kind last reloaded `shown` (the face shows it), not pending.
    private func face(_ shown: ComplicationSnapshot?, at: Date? = nil) -> ComplicationReloadGate {
        let shows = ComplicationRefresh.showsValue(snapshot: shown, now: at ?? now, timeZone: newYork)
        return ComplicationReloadGate(kinds: Dictionary(uniqueKeysWithValues: WatchWidgetKind.allCases.map { kind in
            (kind.rawValue, reloaded(at ?? now, showing: shows[kind]))
        }))
    }

    /// By default the face last reloaded the earlier file.
    private func urgent(
        _ old: ComplicationSnapshot?, _ new: ComplicationSnapshot, gate: ComplicationReloadGate? = nil,
        at: Date? = nil
    ) -> [WatchWidgetKind] {
        ComplicationRefresh.urgentKinds(
            old: old, new: new, now: at ?? now, timeZone: newYork, gate: gate ?? face(old, at: at))
    }

    private func changed(_ old: ComplicationSnapshot?, _ new: ComplicationSnapshot, at: Date? = nil)
        -> [WatchWidgetKind]
    {
        ComplicationRefresh.changedKinds(old: old, new: new, now: at ?? now, timeZone: newYork)
    }

    func testNoEarlierFileIsUrgentForEveryKind() {
        XCTAssertEqual(urgent(nil, snapshot()), WatchWidgetKind.allCases)
    }

    func testAnotherAccountIsUrgentForEveryKind() {
        XCTAssertEqual(urgent(snapshot(), snapshot(account: TestMessages.keyB)), WatchWidgetKind.allCases)
    }

    func testOtherEntryDatesAreUrgentForEveryKind() {
        let session = ComplicationSnapshot.Session(title: "Upper A", startedAtUtc: "2026-12-12T11:59:00Z")
        XCTAssertEqual(urgent(snapshot(), snapshot(session: session)), WatchWidgetKind.allCases, "session start")
        XCTAssertEqual(urgent(snapshot(session: session), snapshot()), WatchWidgetKind.allCases, "session end")
    }

    func testAWeekdaysNewFileIsUrgentForEveryKind() {
        // Wednesday 18:00 to Thursday 07:00 in New York.
        let thursday = WatchTimestamp.date("2026-12-10T12:00:00Z")!
        let old = day("2026-12-09T23:00:00Z", steps: 9000)
        let new = day("2026-12-10T12:00:00Z", steps: 40)
        XCTAssertEqual(urgent(old, new, at: thursday), WatchWidgetKind.allCases)
        XCTAssertEqual(changed(old, new, at: thursday), WatchWidgetKind.allCases)
    }

    func testAFridayFileOnSaturdayIsUrgentForEveryKind() {
        // Friday 18:00 to Saturday 07:00: the old file's expiry is past and the new file's is the
        // weekly Sunday entry, so the entry dates match; the local date still differs.
        let yesterday = ComplicationSnapshot.make(
            accountKey: TestMessages.keyA, healthBody: nil, plansBody: nil, watch: nil, session: nil,
            now: WatchTimestamp.date("2026-12-11T23:00:00Z")!, timeZone: newYork, uses24h: false)
        XCTAssertEqual(
            ComplicationRefresh.entryDates(snapshot: yesterday, now: now, timeZone: newYork),
            ComplicationRefresh.entryDates(snapshot: snapshot(steps: 40), now: now, timeZone: newYork))
        XCTAssertEqual(urgent(yesterday, snapshot(steps: 40)), WatchWidgetKind.allCases)
        XCTAssertEqual(changed(yesterday, snapshot(steps: 40)), WatchWidgetKind.allCases)
        let friday = day("2026-12-11T23:00:00Z", steps: 9000)
        let saturday = day("2026-12-12T12:00:00Z", steps: nil)
        XCTAssertEqual(urgent(friday, saturday), WatchWidgetKind.allCases)
        XCTAssertEqual(changed(friday, saturday), WatchWidgetKind.allCases)
    }

    func testTheDaysFirstStepsAreUrgent() {
        XCTAssertEqual(urgent(snapshot(), snapshot(steps: 40)), [.steps])
    }

    func testSleepAppearingAfterWakingIsUrgent() {
        XCTAssertEqual(urgent(snapshot(steps: 40), snapshot(steps: 40, asleep: 420)), [.sleep])
        XCTAssertEqual(urgent(snapshot(), snapshot(steps: 40, asleep: 420)), [.sleep, .steps])
    }

    func testAChangedValueIsNotUrgent() {
        XCTAssertEqual(urgent(snapshot(steps: 6400), snapshot(steps: 6500)), [])
        XCTAssertEqual(urgent(snapshot(asleep: 400), snapshot(asleep: 420)), [])
    }

    func testAValueThatGoesAwayIsNotUrgent() {
        XCTAssertEqual(urgent(snapshot(steps: 6400), snapshot()), [])
    }

    func testTheSameFileIsNotUrgent() {
        XCTAssertEqual(urgent(snapshot(steps: 6400, asleep: 420), snapshot(steps: 6400, asleep: 420)), [])
        XCTAssertEqual(
            urgent(snapshot(steps: 6400), snapshot(steps: 6400), gate: ComplicationReloadGate()), [],
            "nothing changed, so nothing is urgent, whatever the face shows")
    }

    func testAValueBackOnAFaceThatStillShowsOneIsNotUrgent() {
        // The face reloaded steps, the next file had none (held back), now steps are back:
        // the earlier file showed no value, but the face never stopped showing one.
        XCTAssertEqual(urgent(snapshot(), snapshot(steps: 6400), gate: face(snapshot(steps: 6200))), [])
    }

    func testAValueOnAFaceThatShowsNoneIsUrgent() {
        // The face last reloaded a dash; the earlier file already had a value that was held back.
        XCTAssertEqual(urgent(snapshot(steps: 30), snapshot(steps: 40), gate: face(snapshot())), [.steps])
    }

    func testAnUnknownFaceCountsAsShowingNoValue() {
        // nil: never reloaded, or a gate file from before the face was recorded.
        XCTAssertEqual(urgent(snapshot(steps: 6400), snapshot(steps: 6500), gate: ComplicationReloadGate()), [.steps])
    }

    func testUrgentKindsAreAlwaysChangedKinds() {
        let session = ComplicationSnapshot.Session(title: "Upper A", startedAtUtc: "2026-12-12T11:59:00Z")
        let empty = ComplicationReloadGate()
        let cases: [(ComplicationSnapshot?, ComplicationSnapshot, ComplicationReloadGate)] = [
            (nil, snapshot(), empty),
            (snapshot(), snapshot(account: TestMessages.keyB), face(snapshot())),
            (snapshot(), snapshot(session: session), face(snapshot())),
            (day("2026-12-11T23:00:00Z", steps: 9000), day("2026-12-12T12:00:00Z", steps: nil), empty),
            (snapshot(), snapshot(steps: 40, asleep: 420), face(snapshot())),
            (snapshot(), snapshot(steps: 40, asleep: 420), empty),
            (snapshot(steps: 6400), snapshot(steps: 6500), empty),
            (snapshot(steps: 6400), snapshot(steps: 6400, asleep: 420), empty),
            (snapshot(steps: 6400), snapshot(steps: 6400), empty),
            (snapshot(steps: 6400), snapshot(), face(snapshot())),
        ]
        for (index, (old, new, gate)) in cases.enumerated() {
            let urgentKinds = urgent(old, new, gate: gate)
            XCTAssertTrue(Set(urgentKinds).isSubset(of: Set(changed(old, new))), "case \(index)")
        }
    }

    func testShowsValueTellsTheDashAndOpenAppStatesApart() {
        let empty = snapshot()
        let full = snapshot(steps: 40, asleep: 420)
        func shows(_ kind: WatchWidgetKind, _ snapshot: ComplicationSnapshot?) -> Bool {
            WatchWidgetContent.showsValue(
                kind, content: WatchWidgetContent.content(kind, snapshot: snapshot, now: now, timeZone: newYork))
        }
        XCTAssertFalse(shows(.steps, empty))
        XCTAssertTrue(shows(.steps, full))
        XCTAssertFalse(shows(.sleep, empty))
        XCTAssertTrue(shows(.sleep, full))
        XCTAssertTrue(shows(.energy, empty), "the phone's readiness")
        XCTAssertTrue(shows(.train, empty))
        XCTAssertFalse(shows(.nextWorkout, empty), "choose a program")
        for kind in WatchWidgetKind.allCases { XCTAssertFalse(shows(kind, nil), "open the app") }
        // The map the app records on each reload holds every kind.
        let map = ComplicationRefresh.showsValue(snapshot: full, now: now, timeZone: newYork)
        XCTAssertEqual(Set(map.keys), Set(WatchWidgetKind.allCases))
        for kind in WatchWidgetKind.allCases { XCTAssertEqual(map[kind], shows(kind, full), kind.rawValue) }
        XCTAssertEqual(
            ComplicationRefresh.showsValue(snapshot: nil, now: now, timeZone: newYork),
            Dictionary(uniqueKeysWithValues: WatchWidgetKind.allCases.map { ($0, false) }))
    }

    // MARK: Runs of background wakes (as AppModel.publishComplications)

    /// The file, the gate and every reload so far, publishing like the app in the background.
    private struct Wakes {
        let timeZone: TimeZone
        var file: ComplicationSnapshot?
        var gate: ComplicationReloadGate
        var reloads: [WatchWidgetKind: [Date]] = [:]

        mutating func publish(_ snapshot: ComplicationSnapshot, at now: Date) {
            let previous = file
            let wrote = previous != snapshot
            if wrote { file = snapshot }
            let changed = wrote
                ? ComplicationRefresh.changedKinds(old: previous, new: snapshot, now: now, timeZone: timeZone) : []
            let urgent = wrote
                ? ComplicationRefresh.urgentKinds(old: previous, new: snapshot, now: now, timeZone: timeZone, gate: gate)
                : []
            let shows = ComplicationRefresh.showsValue(snapshot: file, now: now, timeZone: timeZone)
            let decision = gate.decide(changed: changed, urgent: urgent, shows: shows, now: now, foreground: false)
            for kind in decision.reload { reloads[kind, default: []].append(now) }
            gate = decision.next
        }
    }

    func testAValueThatFlapsOnEveryWakeKeepsTheInterval() {
        // Steps come and go on every 5-minute wake for 4 hours, the face showing a value at the
        // start. Each return of the value finds a face that still shows one, so nothing passes
        // the interval: Steps reloads every 40 minutes, not on every other wake.
        let start = snapshot(steps: 6400)
        var wakes = Wakes(timeZone: newYork, file: start, gate: face(start))
        for index in 1...48 {
            wakes.publish(
                index.isMultiple(of: 2) ? snapshot(steps: 6400) : snapshot(),
                at: now.addingTimeInterval(minutes(Double(5 * index))))
        }
        let steps = wakes.reloads[.steps] ?? []
        XCTAssertEqual(steps, [40, 80, 120, 160, 200, 240].map { now.addingTimeInterval(minutes($0)) })
        for (earlier, later) in zip(steps, steps.dropFirst()) {
            XCTAssertGreaterThanOrEqual(later.timeIntervalSince(earlier), ComplicationReloadGate.minBackgroundInterval)
        }
        for kind in WatchWidgetKind.allCases where kind != .steps {
            XCTAssertNil(wakes.reloads[kind], kind.rawValue)
        }
    }

    func testAFlapGetsOneUrgentReloadOnlyAfterTheFaceShowedTheDash() {
        // 15-minute wakes: a capped reload that lands on a dash lets the next value through at
        // once (the face shows no value), and then the interval holds again.
        let start = snapshot(steps: 6400)
        var wakes = Wakes(timeZone: newYork, file: start, gate: face(start))
        for index in 1...8 {
            wakes.publish(
                index.isMultiple(of: 2) ? snapshot(steps: 6400) : snapshot(),
                at: now.addingTimeInterval(minutes(Double(15 * index))))
        }
        XCTAssertEqual(wakes.reloads[.steps], [45, 60, 105, 120].map { now.addingTimeInterval(minutes($0)) })
        XCTAssertEqual(wakes.gate.state(.steps).faceShowsValue, true)
    }

    func testTheCapHoldsAcrossMidnightAfterTheAllKindsReload() {
        func at(_ text: String) -> Date { WatchTimestamp.date(text)! }
        var wakes = Wakes(timeZone: newYork, file: nil, gate: ComplicationReloadGate())
        // Friday evening in New York (23:00 to 23:45), steps on every wake.
        wakes.publish(day("2026-12-12T04:00:00Z", steps: 9000), at: at("2026-12-12T04:00:00Z"))
        wakes.publish(day("2026-12-12T04:15:00Z", steps: 9100), at: at("2026-12-12T04:15:00Z"))
        wakes.publish(day("2026-12-12T04:30:00Z", steps: 9200), at: at("2026-12-12T04:30:00Z"))
        wakes.publish(day("2026-12-12T04:45:00Z", steps: 9300), at: at("2026-12-12T04:45:00Z"))
        // Saturday 00:00:30: no steps yet. Friday's expiry is past and Saturday's equals the weekly
        // Sunday entry, but the local date changed: every kind reloads once.
        wakes.publish(day("2026-12-12T05:00:30Z", steps: nil), at: at("2026-12-12T05:00:30Z"))
        for kind in WatchWidgetKind.allCases {
            XCTAssertEqual(
                wakes.gate.state(kind).lastReloadAt, at("2026-12-12T05:00:30Z"), kind.rawValue)
            XCTAssertFalse(wakes.gate.state(kind).pending, kind.rawValue)
        }
        XCTAssertEqual(wakes.gate.state(.steps).faceShowsValue, false, "the new day's dash")
        // The day's first steps show at once; then the interval holds again.
        wakes.publish(day("2026-12-12T05:15:00Z", steps: 20), at: at("2026-12-12T05:15:00Z"))
        wakes.publish(day("2026-12-12T05:30:00Z", steps: 35), at: at("2026-12-12T05:30:00Z"))
        wakes.publish(day("2026-12-12T05:45:00Z", steps: 50), at: at("2026-12-12T05:45:00Z"))
        wakes.publish(day("2026-12-12T06:00:00Z", steps: 60), at: at("2026-12-12T06:00:00Z"))
        XCTAssertEqual(
            wakes.reloads[.steps],
            ["2026-12-12T04:00:00Z", "2026-12-12T04:45:00Z", "2026-12-12T05:00:30Z", "2026-12-12T05:15:00Z",
             "2026-12-12T06:00:00Z"].map(at))
        for kind in WatchWidgetKind.allCases where kind != .steps {
            XCTAssertEqual(
                wakes.reloads[kind], ["2026-12-12T04:00:00Z", "2026-12-12T05:00:30Z"].map(at), kind.rawValue)
        }
    }

    // MARK: The gate file

    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func testTheGateFileSitsNextToTheSnapshot() {
        let store = ComplicationReloadGateStore(directory: dir)
        XCTAssertEqual(store.fileURL.path, dir.appendingPathComponent("complications/reload-gate.json").path)
        XCTAssertEqual(
            store.fileURL.deletingLastPathComponent().path,
            ComplicationStore(directory: dir).fileURL.deletingLastPathComponent().path)
    }

    func testAMissingOrCorruptGateFileIsAnEmptyGate() throws {
        let store = ComplicationReloadGateStore(directory: dir)
        XCTAssertEqual(store.read(), ComplicationReloadGate())
        try FileManager.default.createDirectory(
            at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{".utf8).write(to: store.fileURL)
        XCTAssertEqual(store.read(), ComplicationReloadGate())
        try Data("[1, 2]".utf8).write(to: store.fileURL)
        XCTAssertEqual(store.read(), ComplicationReloadGate())
    }

    func testAGateFileWithoutTheFaceStateReadsItAsUnknown() throws {
        // Written by the build before the face was recorded.
        let store = ComplicationReloadGateStore(directory: dir)
        try FileManager.default.createDirectory(
            at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let seconds = Int(now.timeIntervalSince1970)
        try Data(#"{"kinds":{"steps":{"lastReloadAt":\#(seconds),"pending":true}}}"#.utf8).write(to: store.fileURL)
        XCTAssertEqual(
            store.read().state(.steps),
            ComplicationReloadGate.KindState(lastReloadAt: now, pending: true, faceShowsValue: nil))
    }

    func testTheGateFileRoundTripsAndIsExcludedFromBackup() throws {
        let store = ComplicationReloadGateStore(directory: dir)
        let saved = gate([
            .steps: ComplicationReloadGate.KindState(lastReloadAt: now, pending: true, faceShowsValue: true),
            .sleep: reloaded(now.addingTimeInterval(-minutes(45)), showing: false),
        ])
        try store.save(saved)
        XCTAssertEqual(store.read(), saved)
        let fresh = URL(fileURLWithPath: store.fileURL.path)
        XCTAssertEqual(try fresh.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        // Saving the empty gate (signed out) resets it.
        try store.save(ComplicationReloadGate())
        XCTAssertEqual(store.read(), ComplicationReloadGate())
    }

    func testTheGateFileHoldsOnlyKindsAndTimes() throws {
        let store = ComplicationReloadGateStore(directory: dir)
        try store.save(gate([
            .steps: ComplicationReloadGate.KindState(lastReloadAt: now, pending: true, faceShowsValue: true),
        ]))
        let text = try String(contentsOf: store.fileURL, encoding: .utf8)
        XCTAssertTrue(text.contains("steps"))
        XCTAssertFalse(text.contains(TestMessages.keyA))
        XCTAssertFalse(text.contains("6400"))
    }
}
