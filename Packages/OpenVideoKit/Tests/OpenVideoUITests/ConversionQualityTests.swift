import XCTest
import OpenVideoCore
import OpenVideoUI

final class ConversionQualityTests: XCTestCase {
    func testTitlesMatchStreamingQuality() {
        XCTAssertEqual(DownloadQuality.original.title, StreamingQuality.original.title)
        XCTAssertEqual(DownloadQuality.p1080.title, StreamingQuality.p1080.title)
        XCTAssertEqual(DownloadQuality.p720.title, StreamingQuality.p720.title)
        XCTAssertEqual(DownloadQuality.p480.title, StreamingQuality.p480.title)
    }

    func testServerValuesUseExplicitRenditionHeights() {
        XCTAssertNil(DownloadQuality.original.serverValue)
        XCTAssertEqual(DownloadQuality.p1080.serverValue, "1080p")
        XCTAssertEqual(DownloadQuality.p720.serverValue, "720p")
        XCTAssertEqual(DownloadQuality.p480.serverValue, "480p")
        XCTAssertEqual(
            DownloadQuality.allCases,
            [.original, .p1080, .p720, .p480]
        )
    }
}
