import XCTest
@testable import BeyondRepWidgetCore

final class FormatTests: XCTestCase {
    func testDurationFormats() {
        XCTAssertEqual("7h 15m", Format.duration(minutes: 435))
        XCTAssertEqual("45m", Format.duration(minutes: 45))
        XCTAssertEqual("—", Format.duration(minutes: nil))
    }

    func testAsOfTwelveAndTwentyFourHour() throws {
        // 2026-12-04T03:12:00Z
        let at = Date(timeIntervalSince1970: 1_796_353_920)
        let zone = try XCTUnwrap(TimeZone(identifier: "Asia/Kolkata"))
        XCTAssertEqual("8:42 AM", Format.clock(at, zone: zone, uses24h: false))
        XCTAssertEqual("08:42", Format.clock(at, zone: zone, uses24h: true))
    }

    func testVolumeInPounds() {
        XCTAssertEqual("18,500 lb", Format.volume(18500, unit: .lb, locale: Locale(identifier: "en_US")))
        XCTAssertEqual("—", Format.volume(nil, unit: .kg, locale: Locale(identifier: "en_US")))
    }

    func testWeightOneDecimal() {
        let us = Locale(identifier: "en_US")
        XCTAssertEqual("78.4 kg", Format.weight(kg: 78.4, unit: .kg, locale: us))
        XCTAssertEqual("172.8 lb", Format.weight(kg: 78.4, unit: .lb, locale: us))
        XCTAssertEqual("—", Format.weight(kg: nil, unit: .kg, locale: us))
    }

    func testCountGroups() {
        let us = Locale(identifier: "en_US")
        XCTAssertEqual("12,345", Format.count(12345, locale: us))
        XCTAssertEqual("—", Format.count(nil, locale: us))
    }
}
