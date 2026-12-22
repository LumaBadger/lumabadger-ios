import Foundation
import XCTest
@testable import LumaBadgerCore
@testable import LumaBadgerNetwork

final class AdvertisedEndpointTests: XCTestCase {
    private let studio = URL(string: "http://studio.local:8080")!
    private let lan = URL(string: "http://192.168.1.20:8080")!

    private func makeClient() -> LumaBadgerAPIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        return LumaBadgerAPIClient(
            configuration: APIConfiguration(
                baseURL: URL(string: "http://127.0.0.1:8080")!,
                token: "secret-token"
            ),
            session: session
        )
    }

    private func response(
        for request: URLRequest,
        status: Int = 200,
        json: String
    ) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response, Data(json.utf8))
    }

    private func bookmark(serverID: String = "server-123") -> ServerBookmark {
        ServerBookmark(name: "Studio", baseURL: studio, serverID: serverID)
    }

    private func advertised(
        _ endpoints: [(url: String, kind: String, label: String)],
        serverID: String = "server-123"
    ) -> ServerEndpointsResponse {
        ServerEndpointsResponse(
            serverID: serverID,
            endpoints: endpoints.map { AdvertisedServerEndpoint(url: $0.url, kind: $0.kind, label: $0.label) }
        )
    }

    func testLookupTreatsNotFoundAsNoAdvertisedEndpoints() async {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/v1/server/endpoints")
            return self.response(for: request, status: 404, json: #"{"detail":"not found"}"#)
        }

        let outcome = await AdvertisedEndpointLookup.lookup(using: makeClient())

        guard case .noneAdvertised = outcome else {
            return XCTFail("Expected no advertised endpoints for a 404 response")
        }
    }

    func testLookupReportsAdvertisedEndpoints() async {
        MockURLProtocol.handler = { request in
            self.response(for: request, json: """
            {
              "server_id": "server-123",
              "endpoints": [{"url": "http://studio.local:8080", "kind": "bonjour", "label": "Studio"}]
            }
            """)
        }

        let outcome = await AdvertisedEndpointLookup.lookup(using: makeClient())

        guard case .advertised(let response) = outcome else {
            return XCTFail("Expected advertised endpoints")
        }
        XCTAssertEqual(response.serverID, "server-123")
        XCTAssertEqual(response.endpoints.count, 1)
    }

    func testLookupReportsFailureForServerErrors() async {
        MockURLProtocol.handler = { request in
            self.response(for: request, status: 500, json: #"{"detail":"boom"}"#)
        }

        let outcome = await AdvertisedEndpointLookup.lookup(using: makeClient())

        guard case .failed = outcome else {
            return XCTFail("Expected a failed lookup for a 500 response")
        }
    }

    func testMergeSkipsMalformedAddresses() {
        let response = advertised([
            ("not a url", "lan", "Broken"),
            ("studio.local:8080", "lan", "Relative"),
            ("http://192.168.1.20:8080", "lan", "LAN")
        ])

        let merged = AdvertisedEndpointMerger.merged(into: bookmark(), advertised: response)

        XCTAssertEqual(merged.endpoints.map { $0.url.absoluteString }, ["http://studio.local:8080", "http://192.168.1.20:8080"])
    }

    func testMergeKeepsDuplicateAddressesAsOneCandidate() {
        let response = advertised([
            ("http://192.168.1.20:8080", "lan", "LAN"),
            ("http://192.168.1.20:8080", "lan", "LAN again")
        ])

        let merged = AdvertisedEndpointMerger.merged(into: bookmark(), advertised: response)

        XCTAssertEqual(merged.endpoints.map { $0.url.absoluteString }, ["http://studio.local:8080", "http://192.168.1.20:8080"])
    }

    func testMergeKeepsCandidateOrderingAndActiveAddress() {
        var existing = bookmark()
        existing.addEndpoint(url: lan, kind: .lan, label: "LAN", makeActive: false)

        let response = advertised([
            ("https://media.example.com", "external", "External"),
            ("http://192.168.1.21:8080", "lan", "LAN 2")
        ])

        let merged = AdvertisedEndpointMerger.merged(into: existing, advertised: response)

        XCTAssertEqual(
            merged.endpoints.map { $0.url.absoluteString },
            ["http://studio.local:8080", "http://192.168.1.20:8080", "https://media.example.com", "http://192.168.1.21:8080"]
        )
        XCTAssertEqual(merged.baseURL.absoluteString, "http://studio.local:8080")
        XCTAssertEqual(merged.activeEndpoint?.url.absoluteString, "http://studio.local:8080")
    }

    func testMergeSkipsPlaintextExternalAddresses() {
        let response = advertised([
            ("http://media.example.com", "external", "Plaintext external"),
            ("https://secure.example.com", "external", "Secure external")
        ])

        let merged = AdvertisedEndpointMerger.merged(into: bookmark(), advertised: response)

        XCTAssertEqual(
            merged.endpoints.map { $0.url.absoluteString },
            ["http://studio.local:8080", "https://secure.example.com"]
        )
    }

    func testMergeIgnoresAdvertisementsFromAnotherServer() {
        let response = advertised([
            ("http://192.168.1.21:8080", "lan", "LAN 2")
        ], serverID: "server-other")

        let merged = AdvertisedEndpointMerger.merged(into: bookmark(), advertised: response)

        XCTAssertEqual(merged.endpoints.map { $0.url.absoluteString }, ["http://studio.local:8080"])
        XCTAssertEqual(merged.serverID, "server-123")
    }
}
