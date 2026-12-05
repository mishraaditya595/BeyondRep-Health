import XCTest
@testable import BeyondRepWidgetCore

final class SnapshotReaderTests: XCTestCase {
    private func parse(_ name: String, _ file: String) throws -> Snapshot? {
        SnapshotReader.parse(try Fixtures.data(name, file))
    }

    private func utc(_ text: String) throws -> Date {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return try XCTUnwrap(f.date(from: text))
    }

    func testEveryValidFixtureParses() throws {
        let files = try Fixtures.files("valid")
        XCTAssertGreaterThanOrEqual(files.count, 6)
        for url in files {
            XCTAssertNotNil(SnapshotReader.parse(try Data(contentsOf: url)), "valid/\(url.lastPathComponent) should parse")
        }
    }

    func testEveryInvalidFixtureIsRejected() throws {
        let files = try Fixtures.files("invalid")
        XCTAssertGreaterThanOrEqual(files.count, 12)
        for url in files {
            XCTAssertNil(SnapshotReader.parse(try Data(contentsOf: url)), "invalid/\(url.lastPathComponent) should be rejected")
        }
    }

    func testFullFixtureValues() throws {
        let s = try XCTUnwrap(try parse("valid", "full"))
        XCTAssertEqual(4, s.training.week.target)
        XCTAssertEqual([0, 1, 0, 1, 0, 0, 0], s.training.week.dayCounts)
        XCTAssertEqual(
            Energy.scored(score: 72, band: .good, headline: "Ready to train", asOf: try utc("2026-12-04T06:45:00Z")),
            s.health?.energy
        )
        XCTAssertEqual(78.4, try XCTUnwrap(s.health?.body?.weightKg), accuracy: 0.0)
        XCTAssertEqual(.kg, s.load)
        XCTAssertTrue(s.uses24h)
        XCTAssertEqual(8400, s.training.week.volume)
        XCTAssertEqual("phone", s.training.activeSession?.source)
        XCTAssertEqual(3, s.training.nextWorkout?.muscleGroups.count)
        XCTAssertEqual(2, s.training.recovery.count)
    }

    func testLearningEnergy() throws {
        let s = try XCTUnwrap(try parse("valid", "energy_learning"))
        guard case .learning? = s.health?.energy else {
            return XCTFail("expected learning energy")
        }
    }

    func testAbsentValuesStayNil() throws {
        let s = try XCTUnwrap(try parse("valid", "no_program"))
        XCTAssertNil(s.training.nextWorkout)
        XCTAssertNil(s.training.week.target)
        XCTAssertNil(try XCTUnwrap(try parse("valid", "training_only")).health)
    }

    func testTruncatedFileIsNoSnapshot() throws {
        let full = try Fixtures.data("valid", "full")
        XCTAssertNil(SnapshotReader.parse(full.dropLast(10)))
    }

    func testReadMissingFileIsNil() {
        XCTAssertNil(SnapshotReader.read(url: URL(fileURLWithPath: "/nonexistent/widgets/snapshot.json")))
    }

    func testDeeplyNestedPayloadIsNoSnapshot() {
        // The 8192-byte cap is checked before parsing, so 8000 '[' (under the cap) is the deepest
        // reachable nesting; it must give nil, not a crash.
        XCTAssertNil(SnapshotReader.parse(Data(String(repeating: "[", count: 8000).utf8)))
        XCTAssertNil(SnapshotReader.parse(Data(String(repeating: "{\"a\":", count: 1600).utf8)))
        XCTAssertNil(SnapshotReader.parse(Data(String(repeating: "[", count: 9000).utf8)))
    }

    func testBooleanWhereIntegerExpectedIsRejected() throws {
        let text = String(decoding: try Fixtures.data("valid", "full"), as: UTF8.self)
        let mutated = text.replacingOccurrences(of: "\"schema_version\": 1", with: "\"schema_version\": true")
        XCTAssertNotEqual(text, mutated)
        XCTAssertNil(SnapshotReader.parse(Data(mutated.utf8)))
    }

    func testNonIntegralNumberForIntegerIsRejected() throws {
        let text = String(decoding: try Fixtures.data("valid", "full"), as: UTF8.self)
        let mutated = text.replacingOccurrences(of: "\"schema_version\": 1", with: "\"schema_version\": 1.5")
        XCTAssertNotEqual(text, mutated)
        XCTAssertNil(SnapshotReader.parse(Data(mutated.utf8)))
        let whole = text.replacingOccurrences(of: "\"schema_version\": 1", with: "\"schema_version\": 1.0")
        XCTAssertNil(SnapshotReader.parse(Data(whole.utf8)))
    }

    func testReadsFromFile() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("snapshot-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: url) }
        try Fixtures.data("valid", "full").write(to: url)
        XCTAssertNotNil(SnapshotReader.read(url: url))
    }
}
