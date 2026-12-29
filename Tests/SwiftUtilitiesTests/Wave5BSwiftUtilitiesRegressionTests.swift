import XCTest
@testable import SwiftUtilities

final class Wave5BSwiftUtilitiesRegressionTests: XCTestCase {
    func testChunkedHandlesNonPositiveSizesWithoutTrapping() {
        XCTAssertEqual([1, 2, 3].chunked(into: 0), [])
        XCTAssertEqual([Int]().chunked(into: 0), [])
        XCTAssertEqual([1, 2, 3].chunked(into: -2), [])
        XCTAssertEqual([1, 2, 3, 4, 5].chunked(into: 2), [[1, 2], [3, 4], [5]])
    }

    func testTruncateClampsNegativeLengthsWithoutTrapping() {
        XCTAssertEqual("hello".truncate(-1), "…")
        XCTAssertEqual("hello".truncate(-5, trailing: nil), "")
        XCTAssertEqual("".truncate(-3), "")
        XCTAssertEqual("hello".truncate(0), "…")
        XCTAssertEqual("hello".truncate(3), "hel…")
        XCTAssertEqual("hello".truncate(5), "hello")
    }
}
