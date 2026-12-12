import Foundation

/// The complication snapshot file `<directory>/complications/snapshot.json`,
/// shared through the App Group with the widget extension. Written
/// atomically, protected until first unlock and excluded from backup; it is
/// the only file that holds watch health values. Never logs its content.
public struct ComplicationStore {
    public static let appGroup = "group.in.beyondrep.app"

    /// The App Group container, nil when the build has no App Group (an
    /// unsigned build); callers then show the open-app state.
    public static func groupDirectory() -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroup)
    }

    public static var writeOptions: Data.WritingOptions {
        #if os(watchOS) || os(iOS)
            return [.atomic, .completeFileProtectionUntilFirstUserAuthentication]
        #else
            return [.atomic]
        #endif
    }

    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public var fileURL: URL {
        directory.appendingPathComponent("complications", isDirectory: true)
            .appendingPathComponent("snapshot.json", isDirectory: false)
    }

    /// Nil when the file is missing, unreadable (before first unlock) or not
    /// a snapshot of this version.
    public func read() -> ComplicationSnapshot? {
        guard let data = try? Data(contentsOf: fileURL),
            let snapshot = try? JSONDecoder().decode(ComplicationSnapshot.self, from: data),
            snapshot.version == ComplicationSnapshot.currentVersion
        else { return nil }
        return snapshot
    }

    /// Writes `snapshot`, or deletes the file for nil (signed out). True when
    /// the file was written or deleted; false when it already held the same
    /// snapshot (or nothing, for nil), so the caller can skip a reload.
    @discardableResult
    public func update(_ snapshot: ComplicationSnapshot?) throws -> Bool {
        let manager = FileManager.default
        guard let snapshot else {
            guard manager.fileExists(atPath: fileURL.path) else { return false }
            try manager.removeItem(at: fileURL)
            return true
        }
        if read() == snapshot { return false }
        try manager.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        try encoder.encode(snapshot).write(to: fileURL, options: Self.writeOptions)
        // An atomic write replaces the file, so the flag is set on every write.
        var url = fileURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
        return true
    }
}

/// The reload gate's state (`ComplicationReloadGate`), `<directory>/complications/reload-gate.json`
/// next to the snapshot, written like it (atomic, protected until first unlock, excluded from
/// backup). It holds widget kinds, reload times and flags only, no health values. A missing or
/// unreadable file is an empty gate. Never logs its content.
public struct ComplicationReloadGateStore {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    public var fileURL: URL {
        directory.appendingPathComponent("complications", isDirectory: true)
            .appendingPathComponent("reload-gate.json", isDirectory: false)
    }

    public func read() -> ComplicationReloadGate {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .secondsSince1970
        guard let data = try? Data(contentsOf: fileURL),
            let gate = try? decoder.decode(ComplicationReloadGate.self, from: data)
        else { return ComplicationReloadGate() }
        return gate
    }

    /// Saving the empty gate resets it (signed out).
    public func save(_ gate: ComplicationReloadGate) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        encoder.dateEncodingStrategy = .secondsSince1970
        try encoder.encode(gate).write(to: fileURL, options: ComplicationStore.writeOptions)
        // An atomic write replaces the file, so the flag is set on every write.
        var url = fileURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }
}
