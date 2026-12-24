import Foundation
import XCTest
import LumaBadgerCore
import LumaBadgerNetwork
import LumaBadgerStorage
@testable import LumaBadgerUI

private final class UnsupportedServerStubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        // Leave this probe pending until the connection race cancels it.
        if request.url?.host == "stalled.local" { return }
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private struct UnsupportedServerStubTokenStore: TokenStore {
    func saveToken(_ token: String, for serverID: UUID) throws {}
    func token(for serverID: UUID) throws -> String? { "abc123" }
    func removeToken(for serverID: UUID) throws {}
}

@MainActor
final class UnsupportedServerConnectionTests: XCTestCase {
    override func setUp() {
        super.setUp()
        URLProtocol.registerClass(UnsupportedServerStubURLProtocol.self)
    }

    override func tearDown() {
        URLProtocol.unregisterClass(UnsupportedServerStubURLProtocol.self)
        UnsupportedServerStubURLProtocol.handler = nil
        super.tearDown()
    }

    func testPairingSurfacesUnsupportedServer() async {
        UnsupportedServerStubURLProtocol.handler = { request in
            try Self.stubResponse(for: request, capabilityVersion: 2)
        }

        let environment = AppEnvironment(database: nil, tokenStore: UnsupportedServerStubTokenStore())
        do {
            try await environment.pairAndSave(
                name: "Old Server",
                baseURL: URL(string: "https://lumabadger.test")!,
                pin: "482913",
                deviceName: "Test Device"
            )
            XCTFail("Expected an unsupported server error")
        } catch {
            guard case .unsupportedServer = error as? APIError else {
                return XCTFail("Unexpected error: \(error)")
            }
        }

        guard case let .unsupportedServer(message) = environment.connectionState else {
            return XCTFail("Expected an unsupported server connection state")
        }
        XCTAssertFalse(message.isEmpty)
        XCTAssertNil(environment.client)
        XCTAssertNil(environment.activeServer)
    }

    func testConnectSurfacesUnsupportedServer() async {
        UnsupportedServerStubURLProtocol.handler = { request in
            try Self.stubResponse(for: request, capabilityVersion: 2)
        }

        var bookmark = ServerBookmark(
            name: "Old Server",
            baseURL: URL(string: "https://lumabadger.test")!
        )
        bookmark.setActiveAddress(bookmark.baseURL, kind: .manual)

        let environment = AppEnvironment(database: nil, tokenStore: UnsupportedServerStubTokenStore())
        environment.sessionProvider = { configuration in
            configuration.protocolClasses = [UnsupportedServerStubURLProtocol.self]
            return URLSession(configuration: configuration)
        }
        await environment.connect(to: bookmark)

        guard case let .unsupportedServer(message) = environment.connectionState else {
            return XCTFail("Expected an unsupported server connection state")
        }
        XCTAssertFalse(message.isEmpty)
        XCTAssertNil(environment.client)
        XCTAssertEqual(environment.unsupportedServerBookmark?.id, bookmark.id)
    }

    func testStalledBonjourReleasesVerifiedFallbackAfterHalfASecond() async {
        UnsupportedServerStubURLProtocol.handler = { request in
            try Self.stubResponse(for: request, capabilityVersion: 6)
        }
        let local = ServerEndpoint(url: URL(string: "http://stalled.local")!, kind: .bonjour)
        let remote = ServerEndpoint(url: URL(string: "https://media.test")!, kind: .external)
        let bookmark = ServerBookmark(
            name: "Media", baseURL: local.url, endpoints: [local, remote], serverID: "server-a"
        )
        let environment = AppEnvironment(database: nil, tokenStore: UnsupportedServerStubTokenStore())
        environment.sessionProvider = { configuration in
            configuration.protocolClasses = [UnsupportedServerStubURLProtocol.self]
            return URLSession(configuration: configuration)
        }

        let start = ContinuousClock.now
        await environment.connect(to: bookmark)
        let elapsed = start.duration(to: .now)
        XCTAssertEqual(environment.activeServer?.baseURL, remote.url)
        XCTAssertGreaterThanOrEqual(elapsed, .milliseconds(500))
        XCTAssertLessThan(elapsed, .seconds(3))
    }

    func testFailedSourceValidationIsRecordedWhenFallbackWins() async {
        UnsupportedServerStubURLProtocol.handler = { request in
            XCTAssertEqual(request.timeoutInterval, 4)
            if request.url?.path == "/api/v1/sources" {
                XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer abc123")
                if request.url?.host == "broken.local" {
                    return try Self.response(for: request, status: 503, json: "{}")
                }
            } else {
                XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
            }
            return try Self.stubResponse(for: request, capabilityVersion: 6)
        }
        let local = ServerEndpoint(url: URL(string: "http://broken.local")!, kind: .bonjour)
        let remote = ServerEndpoint(url: URL(string: "https://media.test")!, kind: .external)
        let bookmark = ServerBookmark(
            name: "Media", baseURL: local.url, endpoints: [local, remote], serverID: "server-a"
        )
        let environment = AppEnvironment(database: nil, tokenStore: UnsupportedServerStubTokenStore())
        environment.sessionProvider = { configuration in
            XCTAssertEqual(configuration.timeoutIntervalForResource, 6)
            configuration.protocolClasses = [UnsupportedServerStubURLProtocol.self]
            return URLSession(configuration: configuration)
        }
        await environment.connect(to: bookmark)
        XCTAssertEqual(environment.activeServer?.baseURL, remote.url)
        XCTAssertNotNil(environment.activeServer?.endpoints.first { $0.id == local.id }?.lastFailedAt)
        XCTAssertNotNil(environment.activeServer?.activeEndpoint?.lastSucceededAt)
    }

    func testSourceValidationDistinguishesTimeoutFromRevocation() async {
        for revoked in [false, true] {
            UnsupportedServerStubURLProtocol.handler = { request in
                if request.url?.path == "/api/v1/sources" {
                    if revoked { return try Self.response(for: request, status: 401, json: "{}") }
                    throw URLError(.timedOut)
                }
                return try Self.stubResponse(for: request, capabilityVersion: 6)
            }
            let environment = AppEnvironment(database: nil, tokenStore: UnsupportedServerStubTokenStore())
            environment.sessionProvider = { configuration in
                configuration.protocolClasses = [UnsupportedServerStubURLProtocol.self]
                return URLSession(configuration: configuration)
            }
            let bookmark = ServerBookmark(
                name: "Media", baseURL: URL(string: "https://media.test")!, serverID: "server-a"
            )
            await environment.connect(to: bookmark)
            XCTAssertFalse(environment.isConnected)
            XCTAssertNil(environment.client)
            XCTAssertEqual(environment.needsRePairing, revoked)
        }
    }

    func testOptionalDiscoveryCannotReplaceANewerConnection() async {
        UnsupportedServerStubURLProtocol.handler = { request in
            try Self.stubResponse(for: request, capabilityVersion: 6)
        }
        let environment = AppEnvironment(database: nil, tokenStore: UnsupportedServerStubTokenStore())
        environment.sessionProvider = { configuration in
            configuration.protocolClasses = [UnsupportedServerStubURLProtocol.self]
            return URLSession(configuration: configuration)
        }
        let first = ServerBookmark(name: "First", baseURL: URL(string: "https://first.test")!, serverID: "server-a")
        let second = ServerBookmark(name: "Second", baseURL: URL(string: "https://second.test")!, serverID: "server-a")
        let response = ServerEndpointsResponse(serverID: "server-a", endpoints: [
            AdvertisedServerEndpoint(url: "https://extra.test", kind: "external", label: "Extra")
        ])
        var lookupCount = 0
        environment.endpointLookup = { [weak environment] _ in
            lookupCount += 1
            if lookupCount == 1 {
                await environment?.connect(to: second)
            }
            return .advertised(response)
        }
        await environment.connect(to: first)
        XCTAssertEqual(lookupCount, 0)
        XCTAssertEqual(environment.activeServer?.id, first.id)
        await environment.refreshConnection()
        XCTAssertEqual(lookupCount, 1)
        XCTAssertEqual(environment.activeServer?.id, second.id)
        XCTAssertEqual(environment.client?.baseURL, second.baseURL)
        XCTAssertEqual(environment.activeServer?.endpoints.count, 1)
        await environment.refreshAdvertisedEndpoints()
        XCTAssertEqual(environment.activeServer?.endpoints.count, 2)
        XCTAssertEqual(environment.activeServer?.baseURL, second.baseURL)
    }

    private static func stubResponse(
        for request: URLRequest,
        capabilityVersion: Int
    ) throws -> (HTTPURLResponse, Data) {
        let path = request.url?.path ?? ""
        if path == "/api/v1/sources" {
            return try response(for: request, status: 200, json: "[]")
        }
        if path == "/api/v1/auth/pair" {
            let body = """
            {
              "server_id": "server-a",
              "id": "d1",
              "device_name": "Test Device",
              "client_token": "abc123",
              "paired_at": 1700000000
            }
            """
            return try response(for: request, status: 201, json: body)
        }
        if path == "/api/v1/server/info" {
            let body = """
            {
              "name": "Old Server",
              "server_id": "server-a",
              "version": "1.0.0",
              "pairing_required": true,
              "pairing_available": false,
              "capability_version": \(capabilityVersion),
              "capabilities": [],
              "audio_capabilities": {"containers": [], "codecs": []}
            }
            """
            return try response(for: request, status: 200, json: body)
        }
        return try response(for: request, status: 404, json: "{}")
    }

    private static func response(
        for request: URLRequest,
        status: Int,
        json: String
    ) throws -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: nil,
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response, Data(json.utf8))
    }
}
