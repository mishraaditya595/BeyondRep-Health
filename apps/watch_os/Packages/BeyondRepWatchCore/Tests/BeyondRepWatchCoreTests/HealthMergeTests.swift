import XCTest
@testable import BeyondRepWatchCore

/// Steps: the phone's count plus what the watch recorded after the phone
/// counted (contract README, "Complication cases").
final class HealthMergeTests: XCTestCase {
    private let asOf = "2026-12-08T13:42:00Z"

    private func phone(steps: Int?, asOf: String? = "2026-12-08T13:42:00Z") -> [String: Any] {
        var raw: [String: Any] = ["local_date": "2026-12-08"]
        if let steps { raw["steps"] = steps }
        if let asOf { raw["as_of_utc"] = asOf }
        return raw
    }

    private func watch(steps: Int?, baseline: StepsBaseline?) -> WatchHealth {
        WatchHealth(localDate: "2026-12-08", steps: steps, stepsBaseline: baseline)
    }

    func testWatchStepsSinceThePhoneCountedAreAdded() {
        let merged = HealthMerge.today(
            snapshot: phone(steps: 6400),
            watch: watch(steps: 5000, baseline: StepsBaseline(phoneAsOfUtc: asOf, steps: 4200)))
        XCTAssertEqual(merged.steps, 7200, "6,400 + (5,000 - 4,200)")
    }

    func testABaselineForAnotherPhoneCountFallsBackToTheLarger() {
        let older = StepsBaseline(phoneAsOfUtc: "2026-12-08T12:00:00Z", steps: 4200)
        XCTAssertEqual(
            HealthMerge.today(snapshot: phone(steps: 6400), watch: watch(steps: 5000, baseline: older)).steps, 6400)
        XCTAssertEqual(
            HealthMerge.today(snapshot: phone(steps: 6400, asOf: nil), watch: watch(steps: 5000, baseline: older))
                .steps,
            6400, "a snapshot without as_of_utc never matches")
    }

    func testWatchBelowItsBaselineNeverLowersThePhoneCount() {
        let merged = HealthMerge.today(
            snapshot: phone(steps: 6400),
            watch: watch(steps: 4000, baseline: StepsBaseline(phoneAsOfUtc: asOf, steps: 4200)))
        XCTAssertEqual(merged.steps, 6400)
    }

    func testWatchAboveThePhoneSumStillWins() {
        // The phone missed some of the watch's own steps before it counted.
        let merged = HealthMerge.today(
            snapshot: phone(steps: 1000),
            watch: watch(steps: 9000, baseline: StepsBaseline(phoneAsOfUtc: asOf, steps: 7000)))
        XCTAssertEqual(merged.steps, 9000, "max(9,000, 1,000 + 2,000)")
    }

    func testABaselineOfZeroAddsEveryWatchStep() {
        let merged = HealthMerge.today(
            snapshot: phone(steps: 6400),
            watch: watch(steps: 300, baseline: StepsBaseline(phoneAsOfUtc: asOf, steps: 0)))
        XCTAssertEqual(merged.steps, 6700)
    }

    func testWithoutABaselineTheLargerOneWins() {
        XCTAssertEqual(
            HealthMerge.today(snapshot: phone(steps: 6400), watch: watch(steps: 5000, baseline: nil)).steps, 6400)
        XCTAssertEqual(
            HealthMerge.today(snapshot: phone(steps: 6400), watch: watch(steps: 7000, baseline: nil)).steps, 7000)
    }

    func testOneSideMissing() {
        let baseline = StepsBaseline(phoneAsOfUtc: asOf, steps: 4200)
        XCTAssertEqual(
            HealthMerge.today(snapshot: phone(steps: nil), watch: watch(steps: 5000, baseline: baseline)).steps, 5000)
        XCTAssertEqual(
            HealthMerge.today(snapshot: phone(steps: 6400), watch: watch(steps: nil, baseline: baseline)).steps, 6400)
        XCTAssertNil(HealthMerge.today(snapshot: nil, watch: nil).steps)
    }
}
