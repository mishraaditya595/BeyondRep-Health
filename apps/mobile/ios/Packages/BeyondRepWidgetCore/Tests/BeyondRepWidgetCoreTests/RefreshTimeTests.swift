import XCTest
@testable import BeyondRepWidgetCore

final class RefreshTimeTests: XCTestCase {
    private typealias T = TestSupport

    // full.json expires at 2026-12-05T00:00:00Z.
    func testNowThenSundayWhenExpiryIsPast() throws {
        let full = try T.load("full")
        let now = T.date("2026-12-05T10:00:00Z")
        XCTAssertEqual(
            [now, T.date("2026-12-06T00:00:00Z")],
            RefreshTime.entryDates(snapshot: full, now: now, zone: T.utc)
        )
    }

    func testExpiryComesFirstWhenSooner() throws {
        let full = try T.load("full")
        let now = T.date("2026-12-04T10:40:00Z")
        XCTAssertEqual(
            [now, T.date("2026-12-05T00:00:00Z"), T.date("2026-12-06T00:00:00Z")],
            RefreshTime.entryDates(snapshot: full, now: now, zone: T.utc)
        )
    }

    func testSundayIsLocalMidnightAndStrictlyAfterNow() throws {
        let full = try T.load("full")
        let kolkata = try XCTUnwrap(TimeZone(identifier: "Asia/Kolkata"))
        // Sunday 2026-12-06 00:00 in Kolkata is 2026-12-05T18:30Z; now is exactly then.
        let now = T.date("2026-12-05T18:30:00Z")
        XCTAssertEqual(
            [now, T.date("2026-12-12T18:30:00Z")],
            RefreshTime.entryDates(snapshot: full, now: now, zone: kolkata)
        )
    }

    func testRefreshDatesAcrossZoneChange() throws {
        let full = try T.load("full")
        let kolkata = try XCTUnwrap(TimeZone(identifier: "Asia/Kolkata"))
        let now = T.date("2026-12-05T18:00:00Z")
        let utc = RefreshTime.entryDates(snapshot: full, now: now, zone: T.utc)
        let ist = RefreshTime.entryDates(snapshot: full, now: now, zone: kolkata)
        XCTAssertEqual(T.date("2026-12-06T00:00:00Z"), utc.last)
        XCTAssertEqual(T.date("2026-12-05T18:30:00Z"), ist.last)
        XCTAssertNotEqual(utc, ist)
    }

    func testDuplicatesAreRemoved() throws {
        let full = try T.load("full")
        let sunday = T.date("2026-12-06T00:00:00Z")
        let s = Snapshot(
            accountKey: full.accountKey, generatedAt: full.generatedAt, localDate: full.localDate,
            expiresAt: sunday, load: full.load, uses24h: full.uses24h, training: full.training, health: full.health
        )
        let now = T.date("2026-12-05T10:00:00Z")
        XCTAssertEqual([now, sunday], RefreshTime.entryDates(snapshot: s, now: now, zone: T.utc))
    }

    func testOnlyNowWithoutSnapshot() {
        let now = T.date("2026-12-05T10:00:00Z")
        XCTAssertEqual([now], RefreshTime.entryDates(snapshot: nil, now: now, zone: T.utc))
    }

    func testSundayItselfRollsToNextWeek() throws {
        let full = try T.load("full")
        let now = T.date("2026-12-06T09:00:00Z")  // a Sunday
        XCTAssertEqual(
            [now, T.date("2026-12-13T00:00:00Z")],
            RefreshTime.entryDates(snapshot: full, now: now, zone: T.utc)
        )
    }
}
