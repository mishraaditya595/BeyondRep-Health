import XCTest
@testable import BeyondRepWatchCore

final class WatchLinkTests: XCTestCase {
    func testParsesEveryAllowedLink() throws {
        XCTAssertEqual(
            WatchLink.allCases.map(\.rawValue),
            ["home", "train", "workout", "today", "energy", "sleep", "heart", "hrv", "steps", "recovery"])
        for link in WatchLink.allCases {
            XCTAssertEqual(link.url.absoluteString, "beyondrep-watch://open/\(link.rawValue)")
            XCTAssertEqual(WatchLink(url: link.url), link)
            XCTAssertEqual(WatchLink(url: try XCTUnwrap(URL(string: link.url.absoluteString))), link)
        }
    }

    func testRejects() throws {
        for text in [
            "beyondrep-watch://open/train?x=1",
            "beyondrep-watch://open/train/extra",
            "beyondrep://open/train",
            "beyondrep-watch://open/readiness",
            "beyondrep-watch://other/train",
            "beyondrep-watch://open/",
            "beyondrep-watch://open/train#x",
            "beyondrep-watch://open/Train",
        ] {
            XCTAssertNil(WatchLink(url: try XCTUnwrap(URL(string: text))), text)
        }
    }
}
