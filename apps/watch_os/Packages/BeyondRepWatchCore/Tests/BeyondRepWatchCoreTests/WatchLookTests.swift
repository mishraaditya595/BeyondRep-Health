import XCTest
@testable import BeyondRepWatchCore

final class WatchLookTests: XCTestCase {
    func testMetricColorsAreTheDesignSystemDarkValues() {
        XCTAssertEqual(MetricColor.training.rgb, 0xE49160)
        XCTAssertEqual(MetricColor.time.rgb, 0xFFD54A)
        XCTAssertEqual(MetricColor.distance.rgb, 0x5CC8FF)
        XCTAssertEqual(MetricColor.heart.rgb, 0xFF6B6B)
        XCTAssertEqual(MetricColor.energy.rgb, 0x4EE6B0)
        XCTAssertEqual(MetricColor.sleep.rgb, 0xC1A9FF)
        XCTAssertEqual(MetricColor.activity.rgb, 0x9BD27E)
        XCTAssertEqual(MetricColor.body.rgb, 0xFF8AC2)
        XCTAssertEqual(MetricColor.allCases.count, 8)
    }

    func testHeartIsNotTheDestructiveRed() {
        XCTAssertNotEqual(MetricColor.heart.rgb, 0xFF8587)
    }

    func testGlanceMetricsMapToTheirColour() {
        XCTAssertEqual(Metric.sleep.color, .sleep)
        XCTAssertEqual(Metric.restingHr.color, .heart)
        XCTAssertEqual(Metric.hrv.color, .heart)
        XCTAssertEqual(Metric.steps.color, .activity)
    }

    func testSleepStagesAreShadesOfSleep() {
        XCTAssertEqual(SleepStageShade.deep.rgb, 0x5B48A8)
        XCTAssertEqual(SleepStageShade.core.rgb, 0x8E7AE0)
        XCTAssertEqual(SleepStageShade.rem.rgb, 0xC1A9FF)
        XCTAssertEqual(SleepStageShade.awake.rgb, 0xB5AA9F)
        XCTAssertEqual(SleepStageShade.rem.rgb, MetricColor.sleep.rgb)
    }

    func testEnergyBandWordsComeFromTheWire() {
        let good = EnergyBand(rawValue: "good")
        XCTAssertEqual(good, .good)
        XCTAssertEqual(good?.word, "Good")
        XCTAssertEqual(good?.isWarning, false)
        XCTAssertEqual(EnergyBand(rawValue: "fair")?.word, "Fair")
        let low = EnergyBand(rawValue: "low")
        XCTAssertEqual(low?.word, "Low")
        XCTAssertEqual(low?.isWarning, true)
        XCTAssertNil(EnergyBand(rawValue: "excellent"))
        XCTAssertNil(EnergyBand(rawValue: "Good"))
        XCTAssertEqual(ReadinessLine(score: 40, band: "low", headline: "x").energyBand?.isWarning, true)
    }

    func testAMissingValueTakesNoColour() {
        XCTAssertNil(MetricColor.heart.forValue("—"))
        XCTAssertNil(MetricColor.heart.forValue(nil))
        XCTAssertEqual(MetricColor.heart.forValue("54"), .heart)
    }

    func testClockFormatsElapsedTime() {
        XCTAssertEqual(WatchLook.clock(0), "0:00")
        XCTAssertEqual(WatchLook.clock(2832), "47:12")
        XCTAssertEqual(WatchLook.clock(4652), "1:17:32")
        XCTAssertEqual(WatchLook.clock(-5), "0:00")
    }

    func testSummaryLinesColourTimeAndHeart() {
        let lines = WatchLook.summaryLines(elapsed: 2832, sets: 12, averageHeartRate: 71)
        XCTAssertEqual(lines, [
            StatLine(label: "Time", value: "47:12", unit: nil, color: .time, spoken: "Time 47:12"),
            StatLine(label: "Sets", value: "12", unit: nil, color: nil, spoken: "Sets 12"),
            StatLine(
                label: "Average heart rate", value: "71", unit: "bpm", color: .heart,
                spoken: "Average heart rate 71 beats per minute"),
        ])
    }

    func testSummaryLinesLeaveOutAnUnknownHeartRate() {
        let lines = WatchLook.summaryLines(elapsed: 2832, sets: 12, averageHeartRate: nil)
        XCTAssertEqual(lines.count, 2)
        XCTAssertTrue(lines.allSatisfy { $0.color != .heart })
    }

    func testFatigueLevelColoursAndWords() {
        XCTAssertEqual(FatigueLevel.light.rgb, 0xE8C8A0)
        XCTAssertEqual(FatigueLevel.moderate.rgb, 0xE49160)
        XCTAssertEqual(FatigueLevel.heavy.rgb, 0xDF5A42)
        XCTAssertEqual(FatigueLevel.allCases.map(\.spoken), ["light fatigue", "moderate fatigue", "heavy fatigue"])
    }

    func testFatigueLevelCutPoints() {
        XCTAssertNil(FatigueLevel.of(loadMilli: 99, recovered: true))
        XCTAssertNil(FatigueLevel.of(loadMilli: 500, recovered: true))
        XCTAssertEqual(FatigueLevel.of(loadMilli: 100, recovered: false), .light)
        XCTAssertEqual(FatigueLevel.of(loadMilli: 399, recovered: false), .light)
        XCTAssertEqual(FatigueLevel.of(loadMilli: 400, recovered: false), .moderate)
        XCTAssertEqual(FatigueLevel.of(loadMilli: 699, recovered: false), .moderate)
        XCTAssertEqual(FatigueLevel.of(loadMilli: 700, recovered: false), .heavy)
        XCTAssertEqual(FatigueLevel.of(loadMilli: 1000, recovered: false), .heavy)
    }

    func testRecoverySpokenNamesTheLevelAndLoad() {
        XCTAssertEqual(
            WatchLook.recoverySpoken(group: "Chest", loadMilli: 700, recovered: false),
            "Chest, heavy fatigue, 70 percent load")
        XCTAssertEqual(
            WatchLook.recoverySpoken(group: "Back", loadMilli: 250, recovered: false),
            "Back, light fatigue, 25 percent load")
        XCTAssertEqual(
            WatchLook.recoverySpoken(group: "Chest", loadMilli: 60, recovered: true), "Chest, recovered")
    }

    func testEffortChoicesAreTheFourWordsInOrder() {
        XCTAssertEqual(EffortChoice.allCases, [.easy, .good, .hard, .max])
        XCTAssertEqual(EffortChoice.allCases.map(\.word), ["Easy", "Good", "Hard", "Max"])
        XCTAssertEqual(EffortChoice.allCases.map(\.hint), ["4+ left", "2-3 left", "1 left", "0 left"])
        XCTAssertEqual(
            EffortChoice.allCases.map(\.spoken),
            ["Easy, 4 or more reps left", "Good, 2 to 3 reps left", "Hard, 1 rep left", "Max, 0 reps left"])
        XCTAssertEqual(EffortChoice.allCases.map(\.rpe), [6, 7.5, 9, 10])
    }
}
