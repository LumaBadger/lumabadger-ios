import XCTest
import OpenVideoCore
import OpenVideoUI

final class ConversionQualityTests: XCTestCase {
    func testTitlesMatchStreamingQuality() {
        XCTAssertEqual(DownloadQuality.original.title, StreamingQuality.original.title)
        XCTAssertEqual(DownloadQuality.high.title, StreamingQuality.p1080.title)
        XCTAssertEqual(DownloadQuality.medium.title, StreamingQuality.p720.title)
        XCTAssertEqual(DownloadQuality.low.title, StreamingQuality.p480.title)
    }
}
