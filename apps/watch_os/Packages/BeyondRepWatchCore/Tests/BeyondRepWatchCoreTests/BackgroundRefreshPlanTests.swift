import XCTest
@testable import BeyondRepWatchCore

final class BackgroundRefreshPlanTests: XCTestCase {
    private func date(_ text: String) -> Date { WatchTimestamp.date(text)! }

    func testNextRefreshIsFifteenMinutesAhead() {
        let now = date("2026-12-09T10:00:00Z")
        XCTAssertEqual(BackgroundRefreshPlan.nextDate(after: now), date("2026-12-09T10:15:00Z"))
    }
}
