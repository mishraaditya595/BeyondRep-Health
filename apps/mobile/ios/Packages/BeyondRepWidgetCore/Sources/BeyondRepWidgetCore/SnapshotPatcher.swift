import Foundation

/// Self-contained on purpose: the Runner target compiles this one file, without the rest of the package.
///
/// Updates only today's steps and active energy inside an existing widget snapshot file, so the
/// app can refresh them from a HealthKit background wake-up without running the Dart code that
/// built the snapshot (ADR-0024 amendment). Everything else in the file stays as the app wrote
/// it, including `generated_at_utc`. Returns nil, and nothing is written, when the file is not a
/// v1 snapshot for today with connected health, has expired, would not change, or would pass the
/// 8192 byte cap, or was generated at or after `readAt` (when the sums were read: the app wrote a
/// newer file meanwhile and its values win). A missing reading leaves that key as it was; a value is never written as 0
/// unless HealthKit reported 0.
public enum SnapshotPatcher {
    /// True when the file is a v1 snapshot with connected health: the cheap check before any read.
    public static func hasConnectedHealth(_ data: Data) -> Bool {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            root["schema_version"] as? Int == 1,
            let health = root["health"] as? [String: Any]
        else { return false }
        return health["connection"] as? String == "connected"
    }

    static let byteCap = 8192

    public static func patched(
        _ data: Data, steps: Int?, activeKcal: Int?, now: Date, zone: TimeZone, readAt: Date? = nil
    ) -> Data? {
        guard steps != nil || activeKcal != nil,
            var root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
            root["schema_version"] as? Int == 1,
            var health = root["health"] as? [String: Any],
            health["connection"] as? String == "connected",
            let localDate = root["local_date"] as? String,
            localDate == dateText(now, zone: zone),
            let expires = root["expires_at_utc"] as? String, let expiry = parse(expires), now < expiry,
            let generated = root["generated_at_utc"] as? String, let generatedAt = parse(generated),
            generatedAt < (readAt ?? now)
        else { return nil }
        let before = health["activity"] as? [String: Any] ?? [:]
        var activity = before
        if let steps { activity["steps"] = min(max(steps, 0), 200_000) }
        if let activeKcal { activity["active_kcal"] = min(max(activeKcal, 0), 20_000) }
        if NSDictionary(dictionary: activity).isEqual(to: before) { return nil }
        health["activity"] = activity
        root["health"] = health
        guard let out = try? JSONSerialization.data(
            withJSONObject: root, options: [.sortedKeys, .withoutEscapingSlashes]),
            out.count <= byteCap
        else { return nil }
        return out
    }

    private static func dateText(_ at: Date, zone: TimeZone) -> String {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let c = calendar.dateComponents([.year, .month, .day], from: at)
        return String(format: "%04d-%02d-%02d", c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    private static func parse(_ text: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f.date(from: text)
    }
}
