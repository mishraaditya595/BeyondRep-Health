import XCTest
@testable import BeyondRepWatchCore

final class BackgroundRefreshPlanTests: XCTestCase {
    private func date(_ text: String) -> Date { WatchTimestamp.date(text)! }

    func testNextRefreshIsFifteenMinutesAhead() {
        let now = date("2026-12-09T10:00:00Z")
        XCTAssertEqual(BackgroundRefreshPlan.nextDate(after: now), date("2026-12-09T10:15:00Z"))
    }

    func testFreshHealthReadSkipsTheObserverRefreshWithinAMinute() {
        let last = date("2026-12-09T10:00:00Z")
        XCTAssertFalse(BackgroundRefreshPlan.shouldRead(now: date("2026-12-09T10:00:30Z"), lastRead: last))
        XCTAssertTrue(BackgroundRefreshPlan.shouldRead(now: date("2026-12-09T10:01:00Z"), lastRead: last))
        XCTAssertTrue(BackgroundRefreshPlan.shouldRead(now: date("2026-12-09T10:00:00Z"), lastRead: nil))
    }
}
