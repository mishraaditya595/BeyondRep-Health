import XCTest
@testable import BeyondRepWidgetCore

final class LinksTests: XCTestCase {
    private let id = "22222222-2222-4222-8222-222222222222"

    func testNextLinkCarriesUuid() {
        XCTAssertEqual("beyondrep://open/workout/next?id=\(id)", Links.next(planUuid: id))
    }

    // Same literal list as the Dart parity test in
    // apps/mobile/test/widgets/widget_destination_test.dart.
    func testStaticLinksMatchDartList() {
        XCTAssertEqual(
            [
                "beyondrep://open/today",
                "beyondrep://open/train",
                "beyondrep://open/workout/active",
                "beyondrep://open/progress",
                "beyondrep://open/recovery",
                "beyondrep://open/health",
                "beyondrep://open/health/energy",
                "beyondrep://open/health/sleep",
                "beyondrep://open/health/heart",
                "beyondrep://open/health/activity",
                "beyondrep://open/health/body",
            ],
            Links.allStatic
        )
    }
}
