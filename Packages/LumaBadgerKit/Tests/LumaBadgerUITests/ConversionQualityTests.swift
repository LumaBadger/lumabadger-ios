import Foundation
import XCTest
import LumaBadgerCore
import LumaBadgerUI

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

    func testLegacyConversionQualityDefaultsAreMigrated() throws {
        let suite = "ConversionQualityTests.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        for (legacy, expected) in [
            ("high", DownloadQuality.p1080),
            ("medium", DownloadQuality.p720),
            ("low", DownloadQuality.p480)
        ] {
            defaults.set(legacy, forKey: DownloadQuality.conversionQualityDefaultsKey)
            DownloadQuality.migrateLegacyDefaults(defaults)
            XCTAssertEqual(
                defaults.string(forKey: DownloadQuality.conversionQualityDefaultsKey),
                expected.rawValue
            )
        }

        defaults.set("original", forKey: DownloadQuality.conversionQualityDefaultsKey)
        DownloadQuality.migrateLegacyDefaults(defaults)
        XCTAssertEqual(
            defaults.string(forKey: DownloadQuality.conversionQualityDefaultsKey),
            "original"
        )
    }
}
