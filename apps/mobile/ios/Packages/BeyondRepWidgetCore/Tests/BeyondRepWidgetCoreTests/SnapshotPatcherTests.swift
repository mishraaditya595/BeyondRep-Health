import XCTest
@testable import BeyondRepWidgetCore

final class SnapshotPatcherTests: XCTestCase {
    private typealias T = TestSupport

    // full.json: generated 2026-12-04T10:30Z, local_date 2026-12-04, expires 2026-12-05T00:00:00.000Z, steps 6400, kcal 310.
    private let now = T.date("2026-12-04T11:00:00Z")

    private func full() throws -> Data { try Fixtures.data("valid", "full") }

    func testPatchedFileStillParsesWithNewValues() throws {
        let out = try XCTUnwrap(SnapshotPatcher.patched(
            try full(), steps: 7200, activeKcal: 350, now: now, zone: T.utc))
        let snapshot = try XCTUnwrap(SnapshotReader.parse(out))
        XCTAssertEqual(snapshot.health?.activity?.steps, 7200)
        XCTAssertEqual(snapshot.health?.activity?.activeKcal, 350)
    }

    func testKeepsGeneratedAtAndOtherValues() throws {
        let original = try XCTUnwrap(SnapshotReader.parse(try full()))
        let out = try XCTUnwrap(SnapshotPatcher.patched(
            try full(), steps: 7200, activeKcal: nil, now: now, zone: T.utc))
        let patched = try XCTUnwrap(SnapshotReader.parse(out))
        XCTAssertEqual(patched.generatedAt, original.generatedAt)
        XCTAssertEqual(patched.health?.activity?.activeKcal, original.health?.activity?.activeKcal)
        XCTAssertEqual(patched.health?.energy, original.health?.energy)
        XCTAssertEqual(patched.training, original.training)
    }

    func testNothingToChangeReturnsNil() throws {
        XCTAssertNil(SnapshotPatcher.patched(try full(), steps: nil, activeKcal: nil, now: now, zone: T.utc))
        XCTAssertNil(SnapshotPatcher.patched(try full(), steps: 6400, activeKcal: 310, now: now, zone: T.utc))
    }

    func testExpiredOrOtherDayReturnsNil() throws {
        XCTAssertNil(SnapshotPatcher.patched(
            try full(), steps: 7000, activeKcal: nil, now: T.date("2026-12-05T00:00:01Z"), zone: T.utc))
        XCTAssertNil(SnapshotPatcher.patched(
            try full(), steps: 7000, activeKcal: nil, now: now,
            zone: try XCTUnwrap(TimeZone(identifier: "Pacific/Kiritimati"))))
    }

    func testNoHealthOrInvalidJsonReturnsNil() throws {
        XCTAssertNil(SnapshotPatcher.patched(
            try Fixtures.data("valid", "training_only"), steps: 100, activeKcal: nil,
            now: now, zone: T.utc))
        XCTAssertNil(SnapshotPatcher.patched(Data("nope".utf8), steps: 1, activeKcal: nil, now: now, zone: T.utc))
    }

    func testClampsToTheContractRange() throws {
        let out = try XCTUnwrap(SnapshotPatcher.patched(
            try full(), steps: 999_999, activeKcal: -5, now: now, zone: T.utc))
        let snapshot = try XCTUnwrap(SnapshotReader.parse(out))
        XCTAssertEqual(snapshot.health?.activity?.steps, 200_000)
        XCTAssertEqual(snapshot.health?.activity?.activeKcal, 0)
    }

    func testAFileNewerThanTheReadIsLeftAlone() throws {
        let generated = try XCTUnwrap(SnapshotReader.parse(try full())).generatedAt
        XCTAssertNil(SnapshotPatcher.patched(
            try full(), steps: 7000, activeKcal: nil, now: now, zone: T.utc, readAt: generated))
        XCTAssertNotNil(SnapshotPatcher.patched(
            try full(), steps: 7000, activeKcal: nil, now: now, zone: T.utc,
            readAt: generated.addingTimeInterval(1)))
    }

    func testHasConnectedHealth() throws {
        XCTAssertTrue(SnapshotPatcher.hasConnectedHealth(try full()))
        XCTAssertFalse(SnapshotPatcher.hasConnectedHealth(try Fixtures.data("valid", "training_only")))
        XCTAssertFalse(SnapshotPatcher.hasConnectedHealth(Data("nope".utf8)))
    }
}
