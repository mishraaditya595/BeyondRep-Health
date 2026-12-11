import XCTest
@testable import BeyondRepWatchCore

/// Runs the shared golden cases in `contracts/watch_link/v1/cases/complications`
/// (rules in the contract README, "Complication cases"; Python reference in
/// `tool/test_watch_complication_cases.py`). Wear-only cases are skipped.
final class ComplicationCaseTests: XCTestCase {
    static let casesDir = "contracts/watch_link/v1/cases/complications"

    private func int(_ value: Any?) -> Int? { (value as? NSNumber)?.intValue }

    /// The snapshot as the app would write it, read back from its JSON file
    /// shape; nil without a binding.
    private func snapshot(_ testCase: [String: Any]) throws -> ComplicationSnapshot? {
        let input = try XCTUnwrap(testCase["input"] as? [String: Any])
        guard let binding = input["binding"] as? [String: Any] else { return nil }
        let device = (input["device"] as? [String: Any]).map {
            WatchHealth(
                localDate: $0["local_date"] as? String ?? "", asleepMinutes: int($0["asleep_minutes"]),
                restingHrBpm: int($0["resting_hr_bpm"]), hrvMs: int($0["hrv_ms"]), steps: int($0["steps"]),
                stepsBaseline: ($0["steps_baseline"] as? [String: Any]).map { baseline in
                    StepsBaseline(
                        phoneAsOfUtc: baseline["phone_as_of_utc"] as? String ?? "",
                        steps: int(baseline["steps"]) ?? -1)
                })
        }
        let session = (input["session"] as? [String: Any]).map {
            ComplicationSnapshot.Session(
                title: $0["title"] as? String ?? "", startedAtUtc: $0["started_at_utc"] as? String ?? "")
        }
        let made = ComplicationSnapshot.make(
            accountKey: try XCTUnwrap(binding["account_key"] as? String),
            healthBody: input["health"] as? [String: Any], plansBody: input["plans"] as? [String: Any],
            watch: device, session: session, now: try now(testCase), timeZone: try zone(testCase),
            uses24h: try XCTUnwrap(testCase["uses_24h"] as? Bool))
        let decoded = try JSONDecoder().decode(ComplicationSnapshot.self, from: JSONEncoder().encode(made))
        XCTAssertEqual(decoded, made)
        return decoded
    }

    private func now(_ testCase: [String: Any]) throws -> Date {
        try XCTUnwrap(WatchTimestamp.date(try XCTUnwrap(testCase["now"] as? String)))
    }

    private func zone(_ testCase: [String: Any]) throws -> TimeZone {
        try XCTUnwrap(TimeZone(identifier: try XCTUnwrap(testCase["zone"] as? String)))
    }

    private func check(_ content: ComplicationContent, _ expected: [String: Any], _ tag: String) {
        XCTAssertEqual(content.state.rawValue, expected["state"] as? String, "\(tag) state")
        XCTAssertEqual(content.short, expected["short"] as? String, "\(tag) short")
        XCTAssertEqual(content.long, expected["long"] as? String, "\(tag) long")
        XCTAssertEqual(content.description, expected["description"] as? String, "\(tag) description")
        XCTAssertEqual(content.link.rawValue, expected["link"] as? String, "\(tag) link")
        let gauge = (expected["gauge"] as? [String: Any]).map {
            ComplicationContent.Gauge(value: int($0["value"]) ?? -1, max: int($0["max"]) ?? -1)
        }
        XCTAssertEqual(content.gauge, gauge, "\(tag) gauge")
        XCTAssertEqual(content.lines, expected["lines"] as? [String] ?? [], "\(tag) lines")
        XCTAssertEqual(content.dots, (expected["dots"] as? [Any] ?? []).compactMap(int), "\(tag) dots")
        let groups = (expected["groups"] as? [[String: Any]] ?? []).map {
            ComplicationSnapshot.Group(
                group: $0["group"] as? String ?? "", loadMilli: int($0["load_milli"]) ?? -1,
                recovered: $0["recovered"] as? Bool ?? false)
        }
        XCTAssertEqual(content.groups, groups, "\(tag) groups")
    }

    func testGoldenCases() throws {
        var ran = 0
        for url in try FixtureLoader.files(in: Self.casesDir) {
            let name = url.lastPathComponent
            let testCase = try XCTUnwrap(
                try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any], name)
            if testCase["only"] as? String == "wear" { continue }
            let expected = try XCTUnwrap(testCase["expected"] as? [String: Any], name)
            XCTAssertEqual(Set(expected.keys), Set(WatchWidgetKind.allCases.map(\.rawValue)), name)
            let snap = try snapshot(testCase)
            for kind in WatchWidgetKind.allCases {
                let content = WatchWidgetContent.content(
                    kind, snapshot: snap, now: try now(testCase), timeZone: try zone(testCase))
                check(content, try XCTUnwrap(expected[kind.rawValue] as? [String: Any]), "\(name) \(kind)")
            }
            ran += 1
        }
        XCTAssertGreaterThanOrEqual(ran, 10)
    }

    func testKindsAreInContractOrder() {
        XCTAssertEqual(
            WatchWidgetKind.allCases.map(\.rawValue),
            ["energy", "next_workout", "train", "weekly", "sleep", "resting_hr", "hrv", "steps", "active_kcal",
             "recovery"])
        XCTAssertEqual(
            WatchWidgetKind.allCases.filter(WatchWidgetContent.isHealth),
            [.energy, .sleep, .restingHr, .hrv, .steps, .activeKcal])
    }

    func testFileRoundTripsThroughJSON() throws {
        let url = try FixtureLoader.repoRoot().appendingPathComponent("\(Self.casesDir)/full_day.json")
        let testCase = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        var made = try XCTUnwrap(try snapshot(testCase))
        made.session = ComplicationSnapshot.Session(title: "Upper A", startedAtUtc: "2026-12-08T13:30:00Z")
        let data = try JSONEncoder().encode(made)
        XCTAssertEqual(try JSONDecoder().decode(ComplicationSnapshot.self, from: data), made)

        let object = try XCTUnwrap(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(object["version"] as? Int, 1)
        XCTAssertEqual(object["local_date"] as? String, "2026-12-08")
        XCTAssertEqual(object["expires_at_utc"] as? String, "2026-12-09T05:00:00Z")
        XCTAssertEqual(
            Set(object.keys),
            ["version", "account_key", "local_date", "expires_at_utc", "uses_24h", "health", "today", "training",
             "session"])
        let health = try XCTUnwrap(object["health"] as? [String: Any])
        XCTAssertEqual(
            Set(health.keys),
            ["as_of_utc", "energy_score", "energy_band", "asleep_minutes", "sleep_score", "resting_hr_bpm",
             "hrv_ms", "steps", "active_kcal"])
        let today = try XCTUnwrap(object["today"] as? [String: Any])
        XCTAssertEqual(Set(today.keys), ["local_date", "title", "exercise_count", "set_count"])
        let training = try XCTUnwrap(object["training"] as? [String: Any])
        XCTAssertEqual(
            Set(training.keys), ["local_date", "week", "recovery", "next_position", "round_length"])
        let week = try XCTUnwrap(training["week"] as? [String: Any])
        XCTAssertEqual(Set(week.keys), ["week_start_local_date", "workouts_done", "target", "day_counts"])
        let group = try XCTUnwrap((training["recovery"] as? [[String: Any]])?.first)
        XCTAssertEqual(Set(group.keys), ["group", "load_milli", "recovered"])
        XCTAssertEqual(Set(try XCTUnwrap(object["session"] as? [String: Any]).keys), ["title", "started_at_utc"])
    }

    func testHealthIsNilWhenNoValueRemains() throws {
        let now = try XCTUnwrap(WatchTimestamp.date("2026-12-08T14:00:00Z"))
        let zone = try XCTUnwrap(TimeZone(identifier: "America/New_York"))
        let yesterday: [String: Any] = ["local_date": "2026-12-07", "as_of_utc": "2026-12-07T13:00:00Z", "steps": 100]
        let made = ComplicationSnapshot.make(
            accountKey: "k", healthBody: yesterday, plansBody: nil,
            watch: WatchHealth(localDate: "2026-12-07", steps: 50), session: nil, now: now, timeZone: zone,
            uses24h: false)
        XCTAssertNil(made.health)
        XCTAssertNil(made.today)
        XCTAssertNil(made.training)
    }

    func testSnapshotFromAnotherDayShowsHealthAsMissing() throws {
        let url = try FixtureLoader.repoRoot().appendingPathComponent("\(Self.casesDir)/full_day.json")
        let testCase = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        let made = try snapshot(testCase)
        let nextDay = try XCTUnwrap(WatchTimestamp.date("2026-12-09T14:00:00Z"))
        let content = WatchWidgetContent.content(
            .steps, snapshot: made, now: nextDay, timeZone: try zone(testCase))
        XCTAssertEqual(content.short, "—")
        XCTAssertEqual(content.description, "Steps not available")
    }
}
