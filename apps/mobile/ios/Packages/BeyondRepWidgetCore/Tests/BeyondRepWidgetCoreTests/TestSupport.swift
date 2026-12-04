import XCTest
@testable import BeyondRepWidgetCore

/// Shared helpers for the content tests: fixtures, dates and Snapshot copies (its fields are `let`).
enum TestSupport {
    static let utc = TimeZone(identifier: "UTC") ?? TimeZone(secondsFromGMT: 0)!
    static let us = Locale(identifier: "en_US")

    static func date(_ text: String) -> Date {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: text) ?? Date(timeIntervalSince1970: 0)
    }

    static func load(_ name: String) throws -> Snapshot {
        try XCTUnwrap(SnapshotReader.parse(try Fixtures.data("valid", name)), "fixture \(name)")
    }

    static func replacing(_ s: Snapshot, training: Training? = nil) -> Snapshot {
        Snapshot(
            accountKey: s.accountKey, generatedAt: s.generatedAt, localDate: s.localDate, expiresAt: s.expiresAt,
            load: s.load, uses24h: s.uses24h, training: training ?? s.training, health: s.health
        )
    }

    static func replacing(_ s: Snapshot, health: Health?) -> Snapshot {
        Snapshot(
            accountKey: s.accountKey, generatedAt: s.generatedAt, localDate: s.localDate, expiresAt: s.expiresAt,
            load: s.load, uses24h: s.uses24h, training: s.training, health: health
        )
    }

    static func replacing(
        _ t: Training, activeSession: ActiveSession?? = nil, recovery: [RecoveryGroup]? = nil
    ) -> Training {
        Training(
            activeSession: activeSession ?? t.activeSession, nextWorkout: t.nextWorkout, week: t.week,
            recovery: recovery ?? t.recovery, latestWorkout: t.latestWorkout
        )
    }

    static func idle(_ s: Snapshot) -> Snapshot {
        let t = s.training
        return replacing(s, training: Training(
            activeSession: nil, nextWorkout: t.nextWorkout, week: t.week, recovery: t.recovery,
            latestWorkout: t.latestWorkout
        ))
    }

    static func health(
        _ h: Health, stale: Bool? = nil, energy: Energy?? = nil, activity: Activity?? = nil
    ) -> Health {
        Health(
            stale: stale ?? h.stale, energy: energy ?? h.energy, sleep: h.sleep, heart: h.heart,
            activity: activity ?? h.activity, body: h.body
        )
    }

    static func inputs(_ s: Snapshot?, now: Date? = nil, zone: TimeZone? = nil) -> ContentInputs {
        ContentInputs(
            snapshot: s, now: now ?? date("2026-12-04T10:40:00Z"), zone: zone ?? utc, locale: us
        )
    }
}

enum NotReady: Error { case noSnapshot }

/// The body, footer and link of a `.ready` content, or a thrown error.
func ready<T>(_ c: Content<T>) throws -> (body: T, footer: Footer?, link: String) {
    guard case let .ready(body, footer, link) = c else { throw NotReady.noSnapshot }
    return (body, footer, link)
}
