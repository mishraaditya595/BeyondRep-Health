import XCTest
@testable import BeyondRepWatchCore

final class RestPulsePlanTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_792_000_000)

    func testNoDeadlineGivesNoPulses() {
        XCTAssertEqual(RestPulsePlan.pulses(deadline: nil, now: now), [])
    }

    func testLongRestHasWarningTenSecondsBeforeEnd() {
        let deadline = now.addingTimeInterval(60)
        XCTAssertEqual(
            RestPulsePlan.pulses(deadline: deadline, now: now),
            [.warning(deadline.addingTimeInterval(-10)), .end(deadline)])
    }

    func testTenSecondsOrLessLeftHasOnlyEnd() {
        let ten = now.addingTimeInterval(10)
        XCTAssertEqual(RestPulsePlan.pulses(deadline: ten, now: now), [.end(ten)])
        let three = now.addingTimeInterval(3)
        XCTAssertEqual(RestPulsePlan.pulses(deadline: three, now: now), [.end(three)])
    }

    func testJustPastDeadlineStillGivesEnd() {
        let deadline = now.addingTimeInterval(-4)
        XCTAssertEqual(RestPulsePlan.pulses(deadline: deadline, now: now), [.end(deadline)])
        let edge = now.addingTimeInterval(-5)
        XCTAssertEqual(RestPulsePlan.pulses(deadline: edge, now: now), [.end(edge)])
    }

    func testLongPastDeadlineGivesNothing() {
        XCTAssertEqual(RestPulsePlan.pulses(deadline: now.addingTimeInterval(-5.1), now: now), [])
    }
}
