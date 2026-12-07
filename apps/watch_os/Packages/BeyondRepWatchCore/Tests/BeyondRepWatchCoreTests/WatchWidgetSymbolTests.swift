import XCTest
@testable import BeyondRepWatchCore

/// A bare number on a watch face says nothing (owner report 2026-12-07): each kind has an
/// SF Symbol that the round complications show with the value.
final class WatchWidgetSymbolTests: XCTestCase {
    func testEveryKindHasASymbol() {
        for kind in WatchWidgetKind.allCases {
            XCTAssertFalse(kind.symbol.isEmpty, "\(kind)")
        }
    }

    func testEachHealthKindHasItsOwnSymbol() {
        let health = WatchWidgetKind.allCases.filter(WatchWidgetContent.isHealth)
        XCTAssertEqual(Set(health.map(\.symbol)).count, health.count, "\(health.map(\.symbol))")
    }

    func testEnergyIsABoltAndSleepABed() {
        XCTAssertEqual(WatchWidgetKind.energy.symbol, "bolt.fill")
        XCTAssertEqual(WatchWidgetKind.sleep.symbol, "bed.double.fill")
    }
}
