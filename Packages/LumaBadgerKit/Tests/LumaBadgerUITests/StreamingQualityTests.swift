import XCTest
import LumaBadgerUI

final class StreamingQualityTests: XCTestCase {
    func testTitles() {
        XCTAssertEqual(StreamingQuality.original.title, "Original")
        XCTAssertEqual(StreamingQuality.p1080.title, "1080p")
        XCTAssertEqual(StreamingQuality.p720.title, "720p")
        XCTAssertEqual(StreamingQuality.p480.title, "480p")
    }

    func testServerValuesMatchSharedQualityEnum() {
        XCTAssertNil(StreamingQuality.original.serverValue)
        XCTAssertEqual(StreamingQuality.p1080.serverValue, "1080p")
        XCTAssertEqual(StreamingQuality.p720.serverValue, "720p")
        XCTAssertEqual(StreamingQuality.p480.serverValue, "480p")
    }

    func testAllCasesAreOrderedFromHighestToLowest() {
        XCTAssertEqual(
            StreamingQuality.allCases,
            [.original, .p1080, .p720, .p480]
        )
    }
}
