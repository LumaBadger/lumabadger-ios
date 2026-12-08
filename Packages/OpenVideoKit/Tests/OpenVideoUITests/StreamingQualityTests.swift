import XCTest
import OpenVideoUI

final class StreamingQualityTests: XCTestCase {
    func testTitles() {
        XCTAssertEqual(StreamingQuality.original.title, "Original")
        XCTAssertEqual(StreamingQuality.p1080.title, "1080p")
        XCTAssertEqual(StreamingQuality.p720.title, "720p")
        XCTAssertEqual(StreamingQuality.p480.title, "480p")
    }

    func testServerValuesMatchSharedQualityEnum() {
        XCTAssertNil(StreamingQuality.original.serverValue)
        XCTAssertEqual(StreamingQuality.p1080.serverValue, "high")
        XCTAssertEqual(StreamingQuality.p720.serverValue, "medium")
        XCTAssertEqual(StreamingQuality.p480.serverValue, "low")
    }

    func testAllCasesAreOrderedFromHighestToLowest() {
        XCTAssertEqual(
            StreamingQuality.allCases,
            [.original, .p1080, .p720, .p480]
        )
    }
}
