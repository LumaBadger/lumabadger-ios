import XCTest
import LumaBadgerUI

final class ServerAddressTests: XCTestCase {
    func testPastedURLPreservesProxyPrefixAndOverridesFormDefaults() {
        XCTAssertEqual(ServerAddress.makeURL(host: "https://example.org/My%20Media/", port: 8080, secure: false)?.absoluteString,
                       "https://example.org/My%20Media")
        XCTAssertEqual(ServerAddress.makeURL(host: "example.org/videos", port: 8443, secure: true)?.absoluteString,
                       "https://example.org:8443/videos")
        XCTAssertNil(ServerAddress.makeURL(host: "https://user:pass@example.org", port: nil, secure: true))
    }
}
