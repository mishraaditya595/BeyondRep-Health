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
}
