import XCTest
@testable import LumaBadgerCore

final class PairingServerIdentityTests: XCTestCase {
    func testMatchingIdentitiesAreConsistent() {
        XCTAssertTrue(
            PairingServerIdentity.isConsistent(pairingServerID: "server-1", probedServerID: "server-1")
        )
    }

    func testMismatchedIdentitiesAreRejected() {
        XCTAssertFalse(
            PairingServerIdentity.isConsistent(pairingServerID: "server-1", probedServerID: "server-2")
        )
    }

    func testMissingPairingIdentityIsConsistent() {
        XCTAssertTrue(
            PairingServerIdentity.isConsistent(pairingServerID: nil, probedServerID: "server-1")
        )
    }

    func testMissingProbedIdentityIsConsistent() {
        XCTAssertTrue(
            PairingServerIdentity.isConsistent(pairingServerID: "server-1", probedServerID: nil)
        )
    }

    func testResolvedIdentityPrefersPairingIdentity() {
        XCTAssertEqual(
            PairingServerIdentity.resolvedIdentity(
                pairingServerID: "server-1",
                probedServerID: "server-1",
                storedServerID: "server-0"
            ),
            "server-1"
        )
    }

    func testResolvedIdentityFallsBackToProbedIdentity() {
        XCTAssertEqual(
            PairingServerIdentity.resolvedIdentity(
                pairingServerID: nil,
                probedServerID: "server-1",
                storedServerID: "server-0"
            ),
            "server-1"
        )
    }

    func testResolvedIdentityKeepsStoredIdentityWhenNoneIsReported() {
        XCTAssertEqual(
            PairingServerIdentity.resolvedIdentity(
                pairingServerID: nil,
                probedServerID: nil,
                storedServerID: "server-0"
            ),
            "server-0"
        )
    }
}
