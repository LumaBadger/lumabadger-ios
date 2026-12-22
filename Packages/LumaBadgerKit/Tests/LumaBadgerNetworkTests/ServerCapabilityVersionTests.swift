import Foundation
import XCTest
@testable import LumaBadgerNetwork

final class ServerCapabilityVersionTests: XCTestCase {
    private func server(capabilityVersion: Int, capabilities: [String]) -> ServerInfo {
        ServerInfo(
            serverID: "server-1",
            name: "Server",
            version: "1.0.0",
            pairingRequired: false,
            pairingAvailable: false,
            capabilityVersion: capabilityVersion,
            capabilities: capabilities
        )
    }

    func testCapabilityVersion2IsBelowTheSupportedFloor() {
        let info = server(
            capabilityVersion: 2,
            capabilities: ["source_browsing", "hls_transcoding", "downloads", "download_jobs"]
        )
        XCTAssertFalse(ServerCapabilityCompatibility.isSupported(capabilityVersion: info.capabilityVersion))
        XCTAssertEqual(
            ServerCapabilityCompatibility.mismatch(capabilityVersion: info.capabilityVersion),
            .unsupportedCapabilityVersion(2)
        )
        XCTAssertFalse(info.supportsDownloadJobs)
        XCTAssertFalse(info.supportsExplicitStreamingQuality)
        XCTAssertFalse(info.supportsDownloadQualityRenditions)
    }

    func testCapabilityVersion3SupportsDirectDownloadsWithoutConversion() {
        let withJobs = server(
            capabilityVersion: 3,
            capabilities: ["source_browsing", "hls_transcoding", "subtitles", "image_browsing", "downloads", "download_jobs"]
        )
        XCTAssertTrue(ServerCapabilityCompatibility.isSupported(capabilityVersion: withJobs.capabilityVersion))
        XCTAssertEqual(
            ServerCapabilityCompatibility.mismatch(capabilityVersion: withJobs.capabilityVersion),
            .olderCapabilityVersion(3)
        )
        XCTAssertTrue(withJobs.supports(.downloads))
        XCTAssertTrue(withJobs.supports(.subtitles))
        XCTAssertTrue(withJobs.supports(.imageBrowsing))
        XCTAssertFalse(withJobs.supportsDownloadJobs)
        XCTAssertFalse(withJobs.supportsExplicitStreamingQuality)
        XCTAssertFalse(withJobs.supportsDownloadQualityRenditions)
    }

    func testCapabilityVersion3WithoutDownloadJobsIsStillSupported() {
        let info = server(capabilityVersion: 3, capabilities: ["source_browsing", "downloads"])
        XCTAssertTrue(ServerCapabilityCompatibility.isSupported(capabilityVersion: info.capabilityVersion))
        XCTAssertFalse(info.supportsDownloadJobs)
        XCTAssertTrue(info.supports(.downloads))
    }

    func testCapabilityVersion4WithDownloadJobsEnablesConversion() {
        let info = server(
            capabilityVersion: 4,
            capabilities: ["source_browsing", "downloads", "download_jobs"]
        )
        XCTAssertTrue(ServerCapabilityCompatibility.isSupported(capabilityVersion: info.capabilityVersion))
        XCTAssertEqual(
            ServerCapabilityCompatibility.mismatch(capabilityVersion: info.capabilityVersion),
            .olderCapabilityVersion(4)
        )
        XCTAssertTrue(info.supportsDownloadJobs)
        XCTAssertTrue(info.supports(.downloads))
        XCTAssertFalse(info.supportsExplicitStreamingQuality)
        XCTAssertFalse(info.supportsDownloadQualityRenditions)
    }

    func testCapabilityVersion4WithoutDownloadJobsKeepsDirectDownloadsOnly() {
        let info = server(capabilityVersion: 4, capabilities: ["source_browsing", "downloads"])
        XCTAssertTrue(ServerCapabilityCompatibility.isSupported(capabilityVersion: info.capabilityVersion))
        XCTAssertFalse(info.supportsDownloadJobs)
        XCTAssertTrue(info.supports(.downloads))
        XCTAssertFalse(info.supportsDownloadQualityRenditions)
    }
}
