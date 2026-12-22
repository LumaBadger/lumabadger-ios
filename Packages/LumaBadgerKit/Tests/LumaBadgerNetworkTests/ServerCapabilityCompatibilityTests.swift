import Foundation
import XCTest
@testable import LumaBadgerNetwork

final class ServerCapabilityCompatibilityTests: XCTestCase {
    private func makeServerInfo(
        version: String = "1.2.3",
        capabilityVersion: Int
    ) -> ServerInfo {
        ServerInfo(
            serverID: "server-123",
            name: "Studio",
            version: version,
            pairingRequired: true,
            pairingAvailable: true,
            capabilityVersion: capabilityVersion,
            capabilities: []
        )
    }

    func testCurrentCapabilityVersionIsNotAMismatch() {
        XCTAssertTrue(ServerCapabilityCompatibility.isSupported(capabilityVersion: 6))
        XCTAssertNil(ServerCapabilityCompatibility.mismatch(capabilityVersion: 6))
    }

    func testCapabilityVersionAtTheFloorIsSupported() {
        XCTAssertTrue(ServerCapabilityCompatibility.isSupported(capabilityVersion: 3))
        XCTAssertEqual(
            ServerCapabilityCompatibility.mismatch(capabilityVersion: 3),
            .olderCapabilityVersion(3)
        )
    }

    func testCapabilityVersionBelowTheFloorIsUnsupported() {
        XCTAssertFalse(ServerCapabilityCompatibility.isSupported(capabilityVersion: 2))
        XCTAssertEqual(
            ServerCapabilityCompatibility.mismatch(capabilityVersion: 2),
            .unsupportedCapabilityVersion(2)
        )
    }

    func testMissingCapabilityVersionIsAMismatch() {
        XCTAssertFalse(ServerCapabilityCompatibility.isSupported(capabilityVersion: nil))
        XCTAssertEqual(
            ServerCapabilityCompatibility.mismatch(capabilityVersion: nil),
            .missingCapabilityVersion
        )
    }

    func testOlderSupportedCapabilityVersionIsReported() {
        XCTAssertEqual(
            ServerCapabilityCompatibility.mismatch(capabilityVersion: 4),
            .olderCapabilityVersion(4)
        )
    }

    func testLoggingMismatchRecordsServerVersionAndCapabilityVersion() {
        ServerCapabilityCompatibility.logMismatchIfNeeded(
            serverInfo: makeServerInfo(version: "0.9.1", capabilityVersion: 2)
        )
        ServerCapabilityCompatibility.logMismatchIfNeeded(
            serverInfo: makeServerInfo(version: "0.9.2", capabilityVersion: 3)
        )
        ServerCapabilityCompatibility.logMismatchIfNeeded(
            serverInfo: makeServerInfo(version: "1.0.0", capabilityVersion: 6)
        )
    }

    func testLoggingEveryMismatchKindDoesNotFail() {
        ServerCapabilityCompatibility.logMismatch(
            serverVersion: "0.9.1",
            capabilityVersion: 1,
            mismatch: .unsupportedCapabilityVersion(1)
        )
        ServerCapabilityCompatibility.logMismatch(
            serverVersion: "0.9.1",
            capabilityVersion: nil,
            mismatch: .missingCapabilityVersion
        )
        ServerCapabilityCompatibility.logMismatch(
            serverVersion: "0.9.1",
            capabilityVersion: 4,
            mismatch: .olderCapabilityVersion(4)
        )
    }
}
