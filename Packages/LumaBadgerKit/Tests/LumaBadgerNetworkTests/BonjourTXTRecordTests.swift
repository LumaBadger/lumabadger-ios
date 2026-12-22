import Foundation
import XCTest
@testable import LumaBadgerCore
@testable import LumaBadgerNetwork

final class BonjourTXTRecordTests: XCTestCase {
    private let identityEntries = [
        "server_id": "server-1",
        "version": "11.4.0",
        "requires_auth": "true"
    ]

    func testReadsTheThreeFixedKeys() {
        let record = BonjourTXTRecord(entries: identityEntries)

        XCTAssertEqual(record.serverID, "server-1")
        XCTAssertEqual(record.version, "11.4.0")
        XCTAssertEqual(record.requiresPairing, true)
    }

    func testMissingKeysStayUnknown() {
        let record = BonjourTXTRecord(entries: [:])

        XCTAssertNil(record.serverID)
        XCTAssertNil(record.version)
        XCTAssertNil(record.requiresPairing)
    }

    func testRequiresAuthValues() {
        XCTAssertEqual(BonjourTXTRecord(entries: ["requires_auth": "1"]).requiresPairing, true)
        XCTAssertEqual(BonjourTXTRecord(entries: ["requires_auth": "YES"]).requiresPairing, true)
        XCTAssertEqual(BonjourTXTRecord(entries: ["requires_auth": "false"]).requiresPairing, false)
    }

    func testOnlyTheFixedKeysAreRead() {
        XCTAssertEqual(BonjourTXTRecord.supportedKeys, ["server_id", "version", "requires_auth"])
    }

    func testEndpointURLsAreNeverAcceptedFromTheTXTRecord() {
        let hostileEntries = identityEntries.merging([
            "url": "https://attacker.example.com",
            "endpoints": "https://attacker.example.com",
            "endpoint_urls": "https://attacker.example.com",
            "base_url": "https://attacker.example.com",
            "addresses": "https://attacker.example.com"
        ]) { _, hostile in hostile }

        let hostileRecord = BonjourTXTRecord(entries: hostileEntries)

        XCTAssertEqual(hostileRecord, BonjourTXTRecord(entries: identityEntries))

        let server = DiscoveredServer(
            serviceName: "Studio",
            domain: "local.",
            serverID: hostileRecord.serverID,
            version: hostileRecord.version,
            requiresPairing: hostileRecord.requiresPairing
        )

        XCTAssertEqual(server.serverID, "server-1")
        XCTAssertEqual(server.version, "11.4.0")
        XCTAssertEqual(server.requiresPairing, true)
    }
}
