import XCTest
@testable import BeyondRepWatchCore

final class ComplicationStoreTests: XCTestCase {
    private let key = String(repeating: "0123456789abcdef", count: 4)
    private let otherKey = String(repeating: "fedcba9876543210", count: 4)
    private var dir: URL!
    private var store: ComplicationStore!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        store = ComplicationStore(directory: dir)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func snapshot(account: String, steps: Int?) -> ComplicationSnapshot {
        let now = WatchTimestamp.date("2026-12-08T14:00:00Z")!
        let health: [String: Any] = [
            "local_date": "2026-12-08", "as_of_utc": "2026-12-08T13:42:00Z", "steps": steps ?? 0,
        ]
        return ComplicationSnapshot.make(
            accountKey: account, healthBody: steps == nil ? nil : health, plansBody: nil, watch: nil,
            session: nil, now: now, timeZone: TimeZone(identifier: "America/New_York")!, uses24h: false)
    }

    func testWriteIsAtomicExcludedFromBackupAndReadable() throws {
        let written = snapshot(account: key, steps: 6400)
        XCTAssertTrue(try store.update(written))
        XCTAssertEqual(store.fileURL.path, dir.appendingPathComponent("complications/snapshot.json").path)
        XCTAssertEqual(store.read(), written)
        let fresh = URL(fileURLWithPath: store.fileURL.path)
        XCTAssertEqual(try fresh.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        XCTAssertTrue(ComplicationStore.writeOptions.contains(.atomic))
        XCTAssertEqual(ComplicationStore.appGroup, "group.in.beyondrep.app")
    }

    func testReadMissingOrCorruptIsNil() throws {
        XCTAssertNil(store.read())
        try FileManager.default.createDirectory(
            at: store.fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{".utf8).write(to: store.fileURL)
        XCTAssertNil(store.read())
        for kind in WatchWidgetKind.allCases {
            let content = WatchWidgetContent.content(kind, snapshot: store.read(), now: Date(), timeZone: .current)
            XCTAssertEqual(content.state, .openApp)
            XCTAssertEqual(content.link, .home)
        }
    }

    func testUpdateNilDeletesAndReportsChange() throws {
        XCTAssertFalse(try store.update(nil))
        XCTAssertTrue(try store.update(snapshot(account: key, steps: 6400)))
        XCTAssertTrue(try store.update(nil))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.fileURL.path))
        XCTAssertNil(store.read())
        XCTAssertFalse(try store.update(nil))
    }

    func testUpdateSameSnapshotReportsNoChange() throws {
        XCTAssertTrue(try store.update(snapshot(account: key, steps: 6400)))
        XCTAssertFalse(try store.update(snapshot(account: key, steps: 6400)))
        XCTAssertTrue(try store.update(snapshot(account: key, steps: 6500)))
        XCTAssertEqual(store.read()?.health?.steps, 6500)
    }

    func testUpdateForAnotherAccountReplacesFile() throws {
        XCTAssertTrue(try store.update(snapshot(account: key, steps: 6400)))
        XCTAssertTrue(try store.update(snapshot(account: otherKey, steps: nil)))
        let read = try XCTUnwrap(store.read())
        XCTAssertEqual(read.accountKey, otherKey)
        XCTAssertNil(read.health)
        let text = try String(contentsOf: store.fileURL, encoding: .utf8)
        XCTAssertFalse(text.contains(key))
        XCTAssertFalse(text.contains("6400"))
    }
}
