import Foundation

/// Finds contracts/widget_snapshot/v1/fixtures by walking up from this source file.
enum Fixtures {
    enum LoaderError: Error { case contractsNotFound }

    static func repoRoot(from file: String = #filePath) throws -> URL {
        var dir = URL(fileURLWithPath: file).deletingLastPathComponent()
        while dir.path != "/" {
            var isDir: ObjCBool = false
            let candidate = dir.appendingPathComponent("contracts").path
            if FileManager.default.fileExists(atPath: candidate, isDirectory: &isDir), isDir.boolValue {
                return dir
            }
            dir = dir.deletingLastPathComponent()
        }
        throw LoaderError.contractsNotFound
    }

    private static func directory(_ name: String) throws -> URL {
        try repoRoot().appendingPathComponent("contracts/widget_snapshot/v1/fixtures/\(name)")
    }

    /// `.json` files directly inside fixtures/<name> ("valid" or "invalid"), sorted by name.
    static func files(_ name: String) throws -> [URL] {
        try FileManager.default
            .contentsOfDirectory(at: directory(name), includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func data(_ name: String, _ file: String) throws -> Data {
        try Data(contentsOf: directory(name).appendingPathComponent("\(file).json"))
    }
}
