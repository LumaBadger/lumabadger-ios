import Foundation
import XCTest
import LumaBadgerStorage
import LumaBadgerUI

private final class PairingStubURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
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

private struct StubTokenStore: TokenStore {
    func saveToken(_ token: String, for serverID: UUID) throws {}
    func token(for serverID: UUID) throws -> String? { nil }
    func removeToken(for serverID: UUID) throws {}
}

@MainActor
final class PairingIdentityTests: XCTestCase {
    override func setUp() {
        super.setUp()
        URLProtocol.registerClass(PairingStubURLProtocol.self)
    }

    override func tearDown() {
        URLProtocol.unregisterClass(PairingStubURLProtocol.self)
        PairingStubURLProtocol.handler = nil
        super.tearDown()
    }

    func testPairingPersistsReportedServerIdentity() async throws {
        PairingStubURLProtocol.handler = { request in
            try Self.stubResponse(
                for: request,
                pairingServerID: "server-a",
                infoServerID: "server-a"
            )
        }

        let environment = AppEnvironment(database: nil, tokenStore: StubTokenStore())
        try await environment.pairAndSave(
            name: "Test Server",
            baseURL: URL(string: "https://lumabadger.test")!,
            pin: "482913",
            deviceName: "Test Device"
        )

        XCTAssertEqual(environment.activeServer?.serverID, "server-a")
    }

    func testPairingRejectsMismatchedServerIdentity() async {
        PairingStubURLProtocol.handler = { request in
            try Self.stubResponse(
                for: request,
                pairingServerID: "server-a",
                infoServerID: "server-b"
            )
        }

        let environment = AppEnvironment(database: nil, tokenStore: StubTokenStore())
        do {
            try await environment.pairAndSave(
                name: "Test Server",
                baseURL: URL(string: "https://lumabadger.test")!,
                pin: "482913",
                deviceName: "Test Device"
            )
            XCTFail("Expected a mismatched server identity to fail pairing")
        } catch let error as AppEnvironmentError {
            guard case .serverIdentityMismatch = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    private static func stubResponse(
        for request: URLRequest,
        pairingServerID: String,
        infoServerID: String
    ) throws -> (HTTPURLResponse, Data) {
        let path = request.url?.path ?? ""
        if path == "/api/v1/auth/pair" {
            let body = """
            {
              "server_id": "\(pairingServerID)",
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
              "name": "Test Server",
              "server_id": "\(infoServerID)",
              "version": "2.4.0",
              "pairing_required": true,
              "pairing_available": false,
              "capability_version": 6,
              "capabilities": ["device_pairing"],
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
