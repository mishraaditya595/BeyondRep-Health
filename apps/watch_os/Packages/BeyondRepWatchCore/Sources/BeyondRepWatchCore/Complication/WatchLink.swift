import Foundation

/// Where a complication tap opens the watch app (the allowlist shared with
/// Wear OS). A tap only navigates; it never starts a workout.
public enum WatchLink: String, CaseIterable {
    case home, train, workout, today, energy, sleep, heart, hrv, steps, recovery
}

extension WatchLink {
    public static let scheme = "beyondrep-watch"

    /// `beyondrep-watch://open/<link>`.
    public var url: URL {
        URL(string: "\(Self.scheme)://open/\(rawValue)")!
    }

    /// Only `beyondrep-watch://open/<link>` with one allowlisted path
    /// component and nothing else (no query, fragment, user or port).
    public init?(url: URL) {
        guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false),
            parts.scheme == Self.scheme, parts.host == "open", parts.query == nil, parts.fragment == nil,
            parts.user == nil, parts.password == nil, parts.port == nil, parts.path.hasPrefix("/")
        else { return nil }
        self.init(rawValue: String(parts.path.dropFirst()))
    }
}
