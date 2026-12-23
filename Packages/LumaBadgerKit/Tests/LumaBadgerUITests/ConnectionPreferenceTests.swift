import XCTest
import LumaBadgerCore
@testable import LumaBadgerUI

final class ConnectionPreferenceTests: XCTestCase {
    func testLocalSuccessWinsDuringWindow() {
        var race = ConnectionPreference(preferred: 1)
        XCTAssertNil(race.succeeded(0))
        XCTAssertEqual(race.succeeded(1), 1)
    }

    func testExpirationUsesCompletionOrder() {
        var race = ConnectionPreference(preferred: 0)
        XCTAssertNil(race.succeeded(2))
        XCTAssertNil(race.succeeded(1))
        XCTAssertEqual(race.expired(), 2)
    }

    func testPreferredFailureReleasesFallbackImmediately() {
        var race = ConnectionPreference(preferred: 0)
        XCTAssertNil(race.succeeded(2))
        XCTAssertNil(race.failed(1))
        XCTAssertEqual(race.failed(0), 2)
    }

    func testFirstSuccessAfterWindowWins() {
        var race = ConnectionPreference(preferred: 0)
        XCTAssertNil(race.expired())
        XCTAssertEqual(race.succeeded(2), 2)
    }

    func testOnlyLocalNetworksAutomaticallyPreferLocalAddress() {
        let endpoints = [
            ServerEndpoint(url: URL(string: "https://example.org")!, kind: .external),
            ServerEndpoint(url: URL(string: "http://192.0.2.1")!, kind: .lan),
            ServerEndpoint(url: URL(string: "http://media.local")!, kind: .bonjour)
        ]
        XCTAssertEqual(ConnectionPreference.index(in: endpoints, context: .localNetwork, explicit: nil), 1)
        XCTAssertNil(ConnectionPreference.index(in: endpoints, context: .remoteNetwork, explicit: nil))
        XCTAssertEqual(ConnectionPreference.index(in: endpoints, context: .localNetwork, explicit: endpoints[0].id), 0)
    }
}
