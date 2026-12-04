import XCTest
@testable import BeyondRepWidgetCore

final class WidgetStringsTests: XCTestCase {
    func testPlaceholdersAreFilledInOnePass() {
        XCTAssertEqual("2 of 4 this week", WidgetStrings.english(WidgetText(res: .weekOfTarget, args: ["2", "4"])))
        XCTAssertEqual("Energy 72 · Good", WidgetStrings.english(WidgetText(res: .inlineEnergy, args: ["72", "Good"])))
        XCTAssertEqual("Dec 3", WidgetStrings.english(WidgetText(res: .value, args: ["Dec 3"])))
        // An argument that looks like a placeholder is not expanded again.
        XCTAssertEqual("%2$s b", WidgetStrings.format("%1$s %2$s", ["%2$s", "b"]))
        XCTAssertEqual("100%", WidgetStrings.format("100%", []))
    }

    func testEveryCaseHasEnglishAndNoLeftoverPlaceholder() {
        for res in TextRes.allCases {
            let text = WidgetStrings.english(WidgetText(res: res, args: ["A", "B"]))
            XCTAssertFalse(text.isEmpty, "\(res)")
            XCTAssertFalse(text.contains("$s"), "\(res)")
        }
    }

    func testAccessoryOnlyTexts() {
        func e(_ res: TextRes, _ a: String...) -> String { WidgetStrings.english(WidgetText(res: res, args: a)) }
        XCTAssertEqual("Slept 7h 15m", e(.inlineSlept, "7h 15m"))
        XCTAssertEqual("6,400 steps", e(.inlineSteps, "6,400"))
        XCTAssertEqual("Resting 54 bpm", e(.inlineResting, "54"))
        XCTAssertEqual("HRV 62 ms", e(.inlineHrv, "62"))
    }
}
