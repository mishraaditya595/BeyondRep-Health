import XCTest
@testable import BeyondRepWatchCore

final class ComplicationRefreshTests: XCTestCase {
    private let newYork = TimeZone(identifier: "America/New_York")!

    private func date(_ text: String) -> Date { WatchTimestamp.date(text)! }

    /// Synthetic snapshot for Tuesday 2026-12-08 (week from Sunday 12-06).
    private func snapshot(
        now: String = "2026-12-08T14:00:00Z", dayCounts: [Int] = [1, 0, 0, 0, 0, 0, 0],
        session: ComplicationSnapshot.Session? = nil
    ) -> ComplicationSnapshot {
        let plans: [String: Any] = [
            "generated_at_utc": "2026-12-08T13:00:00Z", "plans": [] as [Any], "recent_exercises": [] as [Any],
            "today": [
                "plan_id": "plan-synthetic-1", "program_id": "program-synthetic-1", "local_date": "2026-12-08",
                "label": "Upper A",
            ],
            "training": [
                "local_date": "2026-12-08",
                "week": [
                    "week_start_local_date": "2026-12-06", "workouts_done": dayCounts.reduce(0, +), "target": 4,
                    "day_counts": dayCounts, "training_minutes": 0, "streak_weeks": 0,
                ],
            ],
        ]
        return ComplicationSnapshot.make(
            accountKey: "synthetic-account", healthBody: nil, plansBody: plans, watch: nil, session: session,
            now: date(now), timeZone: newYork, uses24h: false)
    }

    func testEntryDatesIncludeMidnightAndSunday() {
        let now = date("2026-12-08T14:00:00Z")  // Tuesday 09:00 in New York
        XCTAssertEqual(
            ComplicationRefresh.entryDates(snapshot: snapshot(), now: now, timeZone: newYork),
            [now, date("2026-12-09T05:00:00Z"), date("2026-12-13T05:00:00Z")])
    }

    func testEntryAtSessionCutoff() {
        let session = ComplicationSnapshot.Session(title: "Upper A", startedAtUtc: "2026-12-08T13:00:00Z")
        let snap = snapshot(session: session)
        let now = date("2026-12-08T14:00:00Z")
        let cutoff = date("2026-12-08T19:00:00Z")
        XCTAssertEqual(
            ComplicationRefresh.entryDates(snapshot: snap, now: now, timeZone: newYork),
            [now, cutoff, date("2026-12-09T05:00:00Z"), date("2026-12-13T05:00:00Z")])
        let before = WatchWidgetContent.content(
            .train, snapshot: snap, now: cutoff.addingTimeInterval(-1), timeZone: newYork)
        XCTAssertEqual(before.short, "Resume")
        XCTAssertEqual(before.link, .workout)
        let after = WatchWidgetContent.content(.train, snapshot: snap, now: cutoff, timeZone: newYork)
        XCTAssertEqual(after.short, "Train")
        XCTAssertEqual(after.link, .train)
        // Once the session has ended the cutoff is in the past and gives no entry.
        let later = date("2026-12-08T20:00:00Z")
        XCTAssertEqual(
            ComplicationRefresh.entryDates(snapshot: snap, now: later, timeZone: newYork),
            [later, date("2026-12-09T05:00:00Z"), date("2026-12-13T05:00:00Z")])
    }

    func testRelevanceRanksResumeFirst() {
        func relevance(_ kind: WatchWidgetKind, _ snap: ComplicationSnapshot?, _ now: String) -> Float {
            ComplicationRefresh.relevance(kind, snapshot: snap, now: date(now), timeZone: newYork)
        }
        let session = ComplicationSnapshot.Session(title: "Upper A", startedAtUtc: "2026-12-08T13:00:00Z")
        let running = snapshot(session: session)
        XCTAssertEqual(relevance(.nextWorkout, running, "2026-12-08T14:00:00Z"), 1.0)
        for kind in WatchWidgetKind.allCases where kind != .nextWorkout {
            XCTAssertEqual(relevance(kind, running, "2026-12-08T14:00:00Z"), 0.2, "\(kind)")
        }
        // Tuesday has no workout yet: high in the morning (05:00 to 12:00), low after.
        let idle = snapshot()
        XCTAssertEqual(relevance(.nextWorkout, idle, "2026-12-08T10:00:00Z"), 0.8)  // 05:00
        XCTAssertEqual(relevance(.nextWorkout, idle, "2026-12-08T14:00:00Z"), 0.8)  // 09:00
        XCTAssertEqual(relevance(.nextWorkout, idle, "2026-12-08T17:00:00Z"), 0.3)  // 12:00
        XCTAssertEqual(relevance(.nextWorkout, idle, "2026-12-08T09:59:00Z"), 0.3)  // 04:59
        // Already trained today.
        let trained = snapshot(dayCounts: [1, 0, 1, 0, 0, 0, 0])
        XCTAssertEqual(relevance(.nextWorkout, trained, "2026-12-08T14:00:00Z"), 0.3)
        XCTAssertEqual(relevance(.steps, idle, "2026-12-08T14:00:00Z"), 0.2)
        XCTAssertGreaterThan(
            relevance(.nextWorkout, running, "2026-12-08T14:00:00Z"),
            relevance(.nextWorkout, idle, "2026-12-08T14:00:00Z"))
    }

    // MARK: Which kinds to reload (the watchOS reload budget)

    /// Synthetic snapshot with health and a plan, Tuesday 2026-12-08 09:00 in New York.
    private func health(
        account: String = TestMessages.keyA, steps: Int = 6400, score: Int = 72, band: String = "good",
        planDate: String = "2026-12-08", planLabel: String = "Upper A",
        session: ComplicationSnapshot.Session? = nil
    ) -> ComplicationSnapshot {
        let body: [String: Any] = [
            "local_date": "2026-12-08", "as_of_utc": "2026-12-08T13:42:00Z", "steps": steps,
            "readiness": ["score": score, "band": band] as [String: Any],
        ]
        let plans: [String: Any] = [
            "generated_at_utc": "2026-12-08T13:00:00Z", "plans": [] as [Any], "recent_exercises": [] as [Any],
            "today": [
                "plan_id": "plan-synthetic-1", "program_id": "program-synthetic-1", "local_date": planDate,
                "label": planLabel,
            ],
        ]
        return ComplicationSnapshot.make(
            accountKey: account, healthBody: body, plansBody: plans, watch: nil, session: session,
            now: date("2026-12-08T14:00:00Z"), timeZone: newYork, uses24h: false)
    }

    private func changed(_ old: ComplicationSnapshot?, _ new: ComplicationSnapshot) -> [WatchWidgetKind] {
        ComplicationRefresh.changedKinds(old: old, new: new, now: date("2026-12-08T14:05:00Z"), timeZone: newYork)
    }

    func testNoEarlierFileReloadsEveryKind() {
        XCTAssertEqual(changed(nil, health()), WatchWidgetKind.allCases)
    }

    func testTheSameContentReloadsNothing() {
        XCTAssertEqual(changed(health(), health()), [])
    }

    func testNewStepsReloadOnlySteps() {
        XCTAssertEqual(changed(health(steps: 6400), health(steps: 6500)), [.steps])
    }

    func testAnotherAccountReloadsEveryKind() {
        XCTAssertEqual(changed(health(), health(account: TestMessages.keyB)), WatchWidgetKind.allCases)
    }

    func testOtherEntryDatesReloadEveryKind() {
        // A session that started adds its 6 hour cutoff to the timeline.
        let session = ComplicationSnapshot.Session(title: "Upper A", startedAtUtc: "2026-12-08T14:01:00Z")
        XCTAssertEqual(changed(health(), health(session: session)), WatchWidgetKind.allCases)
    }

    func testAnOlderDaysFileReloadsEveryKind() {
        let yesterday = ComplicationSnapshot.make(
            accountKey: TestMessages.keyA, healthBody: nil, plansBody: nil, watch: nil, session: nil,
            now: date("2026-12-07T14:00:00Z"), timeZone: newYork, uses24h: false)
        XCTAssertEqual(changed(yesterday, health()), WatchWidgetKind.allCases)
    }

    /// A file with nothing in it but the date it was written for, in New York.
    private func bare(_ written: String) -> ComplicationSnapshot {
        ComplicationSnapshot.make(
            accountKey: TestMessages.keyA, healthBody: nil, plansBody: nil, watch: nil, session: nil,
            now: date(written), timeZone: newYork, uses24h: false)
    }

    func testAWeekdaysNewFileReloadsEveryKind() {
        // Wednesday 18:00 to Thursday 07:00: the new file's expiry (Friday 00:00) is a new entry date.
        let now = date("2026-12-10T12:00:00Z")
        XCTAssertEqual(
            ComplicationRefresh.changedKinds(
                old: bare("2026-12-09T23:00:00Z"), new: bare("2026-12-10T12:00:00Z"), now: now, timeZone: newYork),
            WatchWidgetKind.allCases)
    }

    func testFridaysFileOnSaturdayReloadsEveryKind() {
        // Friday 18:00 to Saturday 07:00: the old file's expiry (Saturday 00:00) is past, and the new
        // file's (Sunday 00:00) is the weekly Sunday entry, so both timelines have the same dates.
        let now = date("2026-12-12T12:00:00Z")
        let old = bare("2026-12-11T23:00:00Z")
        let new = bare("2026-12-12T12:00:00Z")
        XCTAssertEqual(
            ComplicationRefresh.entryDates(snapshot: old, now: now, timeZone: newYork),
            ComplicationRefresh.entryDates(snapshot: new, now: now, timeZone: newYork))
        XCTAssertEqual(
            ComplicationRefresh.changedKinds(old: old, new: new, now: now, timeZone: newYork),
            WatchWidgetKind.allCases)
    }

    func testALowEnergyBandReloadsEnergy() {
        XCTAssertEqual(changed(health(band: "fair"), health(band: "low")), [.energy])
        XCTAssertTrue(
            WatchWidgetContent.isLowBand(
                .energy, content: WatchWidgetContent.content(
                    .energy, snapshot: health(band: "low"), now: date("2026-12-08T14:05:00Z"), timeZone: newYork),
                snapshot: health(band: "low")))
        XCTAssertFalse(
            WatchWidgetContent.isLowBand(
                .steps, content: WatchWidgetContent.content(
                    .steps, snapshot: health(band: "low"), now: date("2026-12-08T14:05:00Z"), timeZone: newYork),
                snapshot: health(band: "low")))
    }

    func testAChangeShownOnlyAtALaterEntryIsReloaded() {
        // Tomorrow's plan shows from the midnight entry on; now both read "open to update".
        let old = health(planDate: "2026-12-09", planLabel: "Upper A")
        let new = health(planDate: "2026-12-09", planLabel: "Lower B")
        XCTAssertEqual(
            WatchWidgetContent.content(.nextWorkout, snapshot: old, now: date("2026-12-08T14:05:00Z"), timeZone: newYork),
            WatchWidgetContent.content(.nextWorkout, snapshot: new, now: date("2026-12-08T14:05:00Z"), timeZone: newYork))
        XCTAssertEqual(changed(old, new), [.nextWorkout])
    }

    func testWidgetKindsAreTheExtensionsKindStrings() {
        XCTAssertEqual(WatchWidgetKind.steps.widgetKind, "in.beyondrep.watch.steps")
        XCTAssertEqual(WatchWidgetKind.nextWorkout.widgetKind, "in.beyondrep.watch.next_workout")
        XCTAssertEqual(WatchWidgetKind.restingHr.widgetKind, "in.beyondrep.watch.resting_hr")
        XCTAssertEqual(Set(WatchWidgetKind.allCases.map(\.widgetKind)).count, WatchWidgetKind.allCases.count)
    }
}
