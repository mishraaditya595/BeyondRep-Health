import XCTest
@testable import BeyondRepWatchCore

/// The week the watch reads from its own HealthKit store for the detail
/// screens (ADR-0012 decision 4, amendment 2026-12-14).
final class WatchWeekTests: XCTestCase {
    private typealias M = TestMessages
    private let utc = TimeZone(secondsFromGMT: 0)!
    private let now = TestMessages.date("2026-11-20T09:30:00Z")

    private func sample(_ from: String, _ to: String, _ stage: SleepStage, _ source: String = "com.example.watch")
        -> SleepSample
    {
        SleepSample(from: M.date(from), to: M.date(to), stage: stage, sourceKey: source)
    }

    private func sleep(_ items: [[String: Any]]) -> [SleepSample] {
        items.compactMap { item in
            guard let from = (item["from"] as? String).flatMap(WatchTimestamp.date),
                let to = (item["to"] as? String).flatMap(WatchTimestamp.date),
                let stage = (item["stage"] as? String).flatMap(SleepStage.init(rawValue:)),
                let source = item["source_key"] as? String
            else { return nil }
            return SleepSample(from: from, to: to, stage: stage, sourceKey: source)
        }
    }

    /// Every golden case the Dart test runs through the phone's `buildNights`
    /// gives the same nights and stages here.
    func testEveryWeekGoldenCaseGivesTheExpectedNightsAndStages() throws {
        let files = try FixtureLoader.files(in: "contracts/watch_link/v1/cases/health_week")
        XCTAssertGreaterThanOrEqual(files.count, 4)
        for file in files {
            let name = file.lastPathComponent
            let object = try JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any]
            let c = try XCTUnwrap(object, name)
            let offset = try XCTUnwrap((c["utc_offset_minutes"] as? NSNumber)?.intValue, name)
            let zone = try XCTUnwrap(TimeZone(secondsFromGMT: offset * 60), name)
            let now = try XCTUnwrap((c["now"] as? String).flatMap(WatchTimestamp.date), name)
            let week = WatchHealthDerivation.week(
                sleep: sleep(c["sleep"] as? [[String: Any]] ?? []), dailySteps: [], now: now, timeZone: zone)
            var got: [String: Any] = [:]
            if !week.asleepMinutes.isEmpty { got["nights"] = week.asleepMinutes }
            if let s = week.stages {
                got["stages"] = [
                    "deep_minutes": s.deep, "core_minutes": s.core, "rem_minutes": s.rem, "awake_minutes": s.awake,
                ]
            }
            XCTAssertEqual(NSDictionary(dictionary: got), c["expected"] as? NSDictionary, name)
            XCTAssertTrue(week.steps.isEmpty, name)
        }
    }

    func testWeekIsForTheLocalDateOfNow() {
        // 20:00 UTC on 2026-11-20 is 01:30 on 2026-11-21 in Asia/Kolkata.
        let kolkata = TimeZone(identifier: "Asia/Kolkata")!
        let week = WatchHealthDerivation.week(
            sleep: [], dailySteps: [], now: M.date("2026-11-20T20:00:00Z"), timeZone: kolkata)
        XCTAssertEqual(week.localDate, "2026-11-21")
        XCTAssertTrue(week.asleepMinutes.isEmpty)
        XCTAssertNil(week.stages)
    }

    func testNightsAreDatedByTheirLocalEndDate() {
        // 23:00 to 06:30 UTC ends at 22:30 on 2026-11-19 at UTC-8.
        let west = TimeZone(secondsFromGMT: -8 * 3600)!
        let week = WatchHealthDerivation.week(
            sleep: [sample("2026-11-19T23:00:00Z", "2026-11-20T06:30:00Z", .asleepUnspecified)],
            dailySteps: [], now: M.date("2026-11-20T18:00:00Z"), timeZone: west)
        XCTAssertEqual(week.localDate, "2026-11-20")
        XCTAssertEqual(week.asleepMinutes, ["2026-11-19": 450])
    }

    func testStepsAreTheSixDaysBeforeTodayAndZeroIsMissing() {
        func day(_ iso: String, _ steps: Double) -> DaySteps { DaySteps(start: M.date(iso), steps: steps) }
        let week = WatchHealthDerivation.week(
            sleep: [],
            dailySteps: [
                day("2026-11-13T00:00:00Z", 9000),  // seven days back: outside the week
                day("2026-11-14T00:00:00Z", 8000.4),
                day("2026-11-15T00:00:00Z", 0),
                day("2026-11-16T00:00:00Z", 0.4),
                day("2026-11-19T00:00:00Z", 10_500.5),
                day("2026-11-20T00:00:00Z", 1200),  // today: the tile's merged value is used instead
            ],
            now: now, timeZone: utc)
        XCTAssertEqual(week.steps, ["2026-11-14": 8000, "2026-11-19": 10_501])
    }

    func testDaysBeforeTheEarliestPermittedSampleDateAreLeftOut() {
        // The store keeps samples from 2026-11-17 10:00: the night of the 17th (it starts less
        // than an hour of session gap after that) and the steps of the 16th and 17th could be
        // partial, so they are left out.
        let week = WatchHealthDerivation.week(
            sleep: [
                sample("2026-11-16T23:00:00Z", "2026-11-17T06:00:00Z", .asleepUnspecified),
                sample("2026-11-17T23:00:00Z", "2026-11-18T06:00:00Z", .asleepUnspecified),
            ],
            dailySteps: [
                DaySteps(start: M.date("2026-11-17T00:00:00Z"), steps: 4000),
                DaySteps(start: M.date("2026-11-18T00:00:00Z"), steps: 5000),
            ],
            now: now, timeZone: utc, earliest: M.date("2026-11-17T10:00:00Z"))
        XCTAssertEqual(week.asleepMinutes, ["2026-11-18": 420])
        XCTAssertEqual(week.steps, ["2026-11-18": 5000])
    }

    func testANightStartingWellAfterTheEarliestDateIsKept() {
        // The store's earliest date rolls with the clock (here 12:30 on the 17th). The night of
        // the 18th starts at 23:00 on the 17th, so nothing that could join it is missing, even
        // though noon on the 17th is earlier.
        let week = WatchHealthDerivation.week(
            sleep: [sample("2026-11-17T23:00:00Z", "2026-11-18T06:00:00Z", .asleepUnspecified)],
            dailySteps: [], now: now, timeZone: utc, earliest: M.date("2026-11-17T12:30:00Z"))
        XCTAssertEqual(week.asleepMinutes, ["2026-11-18": 420])
    }

    func testLastNightsStagesNeedDeepOrRem() {
        let staged = WatchHealthDerivation.week(
            sleep: [
                sample("2026-11-19T23:00:00Z", "2026-11-20T02:00:00Z", .light),
                sample("2026-11-20T02:00:00Z", "2026-11-20T02:30:00Z", .rem),
            ], dailySteps: [], now: now, timeZone: utc)
        XCTAssertEqual(staged.stages, SleepStages(deep: 0, core: 180, rem: 30, awake: 0))
        // An older night's stages are never last night's.
        let older = WatchHealthDerivation.week(
            sleep: [
                sample("2026-11-18T23:00:00Z", "2026-11-19T02:00:00Z", .deep),
                sample("2026-11-19T23:00:00Z", "2026-11-20T05:00:00Z", .asleepUnspecified),
            ], dailySteps: [], now: now, timeZone: utc)
        XCTAssertEqual(older.asleepMinutes, ["2026-11-19": 180, "2026-11-20": 360])
        XCTAssertNil(older.stages)
    }

    // MARK: Held between reads

    private let week = WatchWeek(
        localDate: "2026-11-20", asleepMinutes: ["2026-11-19": 400, "2026-11-20": 435],
        stages: SleepStages(deep: 90, core: 270, rem: 75, awake: 45), steps: ["2026-11-19": 10_000])

    func testAFailedReadKeepsOnlyItsOwnPartForTheSameAccountAndDate() {
        let held = HeldWatchWeek(accountKey: M.keyA, week: week)
        let empty = WatchWeek(localDate: "2026-11-20", asleepMinutes: [:], stages: nil, steps: [:])

        let sleepFailed = held.updated(accountKey: M.keyA, read: empty, failed: [.asleep])
        XCTAssertEqual(sleepFailed.week.asleepMinutes, week.asleepMinutes)
        XCTAssertEqual(sleepFailed.week.stages, week.stages)
        XCTAssertEqual(sleepFailed.week.steps, [:], "the steps read worked and found nothing")

        let stepsFailed = held.updated(accountKey: M.keyA, read: empty, failed: [.steps])
        XCTAssertEqual(stepsFailed.week.asleepMinutes, [:])
        XCTAssertNil(stepsFailed.week.stages)
        XCTAssertEqual(stepsFailed.week.steps, week.steps)
    }

    func testANewDateOrAccountKeepsNothingOld() {
        let held = HeldWatchWeek(accountKey: M.keyA, week: week)
        let tomorrow = WatchWeek(localDate: "2026-11-21", asleepMinutes: [:], stages: nil, steps: [:])
        XCTAssertEqual(held.updated(accountKey: M.keyA, read: tomorrow, failed: [.asleep, .steps]).week, tomorrow)
        let other = WatchWeek(localDate: "2026-11-20", asleepMinutes: [:], stages: nil, steps: [:])
        let switched = held.updated(accountKey: M.keyB, read: other, failed: [.asleep, .steps])
        XCTAssertEqual(switched.accountKey, M.keyB)
        XCTAssertEqual(switched.week, other)
        XCTAssertNil(held.ifCurrent(boundKey: M.keyB))
        XCTAssertNil(held.ifCurrent(boundKey: nil))
        XCTAssertEqual(held.ifCurrent(boundKey: M.keyA), week)
    }

    func testTheWeekIsReadAgainOnlyWhenItIsMissingOldOrForAnotherDayOrAccount() {
        let held = HeldWatchWeek(accountKey: M.keyA, week: week)
        let readAt = M.date("2026-11-20T09:20:00Z")
        func due(_ held: HeldWatchWeek?, _ key: String, readAt: Date?, at time: String) -> Bool {
            HeldWatchWeek.readIsDue(held: held, accountKey: key, readAt: readAt, now: M.date(time), timeZone: utc)
        }
        XCTAssertFalse(due(held, M.keyA, readAt: readAt, at: "2026-11-20T09:30:00Z"), "read 10 minutes ago")
        XCTAssertTrue(due(held, M.keyA, readAt: readAt, at: "2026-11-20T09:35:00Z"), "15 minutes have passed")
        XCTAssertTrue(due(held, M.keyA, readAt: nil, at: "2026-11-20T09:30:00Z"), "the app just opened")
        XCTAssertTrue(due(nil, M.keyA, readAt: readAt, at: "2026-11-20T09:30:00Z"), "nothing held")
        XCTAssertTrue(due(held, M.keyB, readAt: readAt, at: "2026-11-20T09:30:00Z"), "another account")
        let pastMidnight = M.date("2026-11-20T23:55:00Z")
        XCTAssertTrue(
            HeldWatchWeek.readIsDue(
                held: held, accountKey: M.keyA, readAt: pastMidnight,
                now: M.date("2026-11-21T00:01:00Z"), timeZone: utc),
            "a new local day")
    }
}
