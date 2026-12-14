import XCTest
@testable import BeyondRepWatchCore

final class HeldWatchHealthTests: XCTestCase {
    private let held = HeldWatchHealth(
        accountKey: TestMessages.keyA, health: WatchHealth(localDate: "2026-10-23", steps: 100))

    func testKeptForTheAccountItWasReadFor() {
        XCTAssertEqual(held.ifCurrent(boundKey: TestMessages.keyA), held.health)
    }

    func testDroppedAfterSignOutOrRebind() {
        XCTAssertNil(held.ifCurrent(boundKey: nil), "account_cleared or sign out removes the binding")
        XCTAssertNil(held.ifCurrent(boundKey: TestMessages.keyB), "another account never sees these values")
    }

    private let full = WatchHealth(localDate: "2026-10-23", asleepMinutes: 400, restingHrBpm: 55, hrvMs: 48, steps: 100)

    func testFailedFieldKeepsTheHeldValueForTheSameAccountAndDate() {
        let before = HeldWatchHealth(accountKey: TestMessages.keyA, health: full)
        let read = WatchHealth(localDate: "2026-10-23", asleepMinutes: nil, restingHrBpm: nil, hrvMs: 50, steps: 300)
        let after = before.updated(accountKey: TestMessages.keyA, read: read, failed: [.asleep, .hrv])
        XCTAssertEqual(after.health.asleepMinutes, 400, "failed query keeps the held value")
        XCTAssertNil(after.health.restingHrBpm, "no data (not an error) clears it")
        XCTAssertEqual(after.health.hrvMs, 50, "a failed field still takes the new value if one was derived")
        XCTAssertEqual(after.health.steps, 300)
    }

    private let baseline = StepsBaseline(phoneAsOfUtc: "2026-10-23T01:40:00Z", steps: 80)

    func testTheStepsBaselineIsTakenFromTheNewRead() {
        let before = HeldWatchHealth(
            accountKey: TestMessages.keyA,
            health: WatchHealth(localDate: "2026-10-23", steps: 100, stepsBaseline: baseline))
        let newer = StepsBaseline(phoneAsOfUtc: "2026-10-23T03:00:00Z", steps: 120)
        let read = WatchHealth(localDate: "2026-10-23", steps: 300, stepsBaseline: newer)
        XCTAssertEqual(before.updated(accountKey: TestMessages.keyA, read: read, failed: []).health, read)
        let noBaseline = WatchHealth(localDate: "2026-10-23", steps: 300)
        XCTAssertNil(
            before.updated(accountKey: TestMessages.keyA, read: noBaseline, failed: []).health.stepsBaseline,
            "a read without a baseline drops the held one")
    }

    func testAFailedBaselineReadKeepsTheHeldBaselineForTheSamePhoneCount() {
        // Steps were read, the baseline query failed: the held baseline is still for this phone count.
        let before = HeldWatchHealth(
            accountKey: TestMessages.keyA,
            health: WatchHealth(localDate: "2026-10-23", steps: 100, stepsBaseline: baseline))
        let read = WatchHealth(localDate: "2026-10-23", steps: 300)
        let after = before.updated(
            accountKey: TestMessages.keyA, read: read, failed: [], phoneAsOfUtc: baseline.phoneAsOfUtc)
        XCTAssertEqual(after.health.steps, 300)
        XCTAssertEqual(after.health.stepsBaseline, baseline)
    }

    func testTheHeldBaselineIsDroppedForANewerPhoneCount() {
        let before = HeldWatchHealth(
            accountKey: TestMessages.keyA,
            health: WatchHealth(localDate: "2026-10-23", steps: 100, stepsBaseline: baseline))
        let read = WatchHealth(localDate: "2026-10-23", steps: 300)
        XCTAssertNil(
            before.updated(
                accountKey: TestMessages.keyA, read: read, failed: [], phoneAsOfUtc: "2026-10-23T03:00:00Z"
            ).health.stepsBaseline)
        XCTAssertNil(
            before.updated(accountKey: TestMessages.keyA, read: read, failed: [], phoneAsOfUtc: nil)
                .health.stepsBaseline, "no phone count today")
    }

    func testANewBaselineReplacesTheHeldOneForTheSamePhoneCount() {
        let before = HeldWatchHealth(
            accountKey: TestMessages.keyA,
            health: WatchHealth(localDate: "2026-10-23", steps: 100, stepsBaseline: baseline))
        let reread = StepsBaseline(phoneAsOfUtc: baseline.phoneAsOfUtc, steps: 85)
        let read = WatchHealth(localDate: "2026-10-23", steps: 300, stepsBaseline: reread)
        XCTAssertEqual(
            before.updated(accountKey: TestMessages.keyA, read: read, failed: [], phoneAsOfUtc: baseline.phoneAsOfUtc)
                .health.stepsBaseline, reread)
    }

    func testTheHeldBaselineForTheSamePhoneCountIsNotKeptAcrossAccountOrDate() {
        let before = HeldWatchHealth(
            accountKey: TestMessages.keyA,
            health: WatchHealth(localDate: "2026-10-23", steps: 100, stepsBaseline: baseline))
        let nextDay = WatchHealth(localDate: "2026-10-24", steps: 300)
        XCTAssertNil(
            before.updated(accountKey: TestMessages.keyA, read: nextDay, failed: [], phoneAsOfUtc: baseline.phoneAsOfUtc)
                .health.stepsBaseline)
        let sameDay = WatchHealth(localDate: "2026-10-23", steps: 300)
        XCTAssertNil(
            before.updated(accountKey: TestMessages.keyB, read: sameDay, failed: [], phoneAsOfUtc: baseline.phoneAsOfUtc)
                .health.stepsBaseline)
    }

    func testAFailedStepsReadKeepsTheHeldStepsAndBaseline() {
        let before = HeldWatchHealth(
            accountKey: TestMessages.keyA,
            health: WatchHealth(localDate: "2026-10-23", steps: 100, stepsBaseline: baseline))
        let read = WatchHealth(localDate: "2026-10-23", hrvMs: 50)
        let after = before.updated(accountKey: TestMessages.keyA, read: read, failed: [.steps])
        XCTAssertEqual(after.health.steps, 100)
        XCTAssertEqual(after.health.stepsBaseline, baseline)
    }

    func testTheHeldBaselineIsNotKeptAcrossAccountOrDate() {
        let before = HeldWatchHealth(
            accountKey: TestMessages.keyA,
            health: WatchHealth(localDate: "2026-10-23", steps: 100, stepsBaseline: baseline))
        let nextDay = WatchHealth(localDate: "2026-10-24")
        XCTAssertNil(
            before.updated(accountKey: TestMessages.keyA, read: nextDay, failed: [.steps]).health.stepsBaseline)
        let sameDay = WatchHealth(localDate: "2026-10-23")
        XCTAssertNil(
            before.updated(accountKey: TestMessages.keyB, read: sameDay, failed: [.steps]).health.stepsBaseline)
    }

    func testFailedFieldIsNotKeptAcrossAccountOrDate() {
        let before = HeldWatchHealth(accountKey: TestMessages.keyA, health: full)
        let read = WatchHealth(localDate: "2026-10-24")
        XCTAssertEqual(before.updated(accountKey: TestMessages.keyA, read: read, failed: [.steps]).health, read)
        let sameDay = WatchHealth(localDate: "2026-10-23")
        XCTAssertEqual(before.updated(accountKey: TestMessages.keyB, read: sameDay, failed: [.steps]).health, sameDay)
    }
}
