import Foundation
import XCTest
@testable import LumaBadgerNetwork

final class UnsupportedServerTests: XCTestCase {
    override func tearDown() {
        MockURLProtocol.handler = nil
        super.tearDown()
    }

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

    private func response(for request: URLRequest, json: String) -> (HTTPURLResponse, Data) {
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: 200,
            httpVersion: "HTTP/1.1",
            headerFields: ["Content-Type": "application/json"]
        )!
        return (response, Data(json.utf8))
    }

    func testServerInfoRejectsCapabilityVersionBelowFloor() async {
        MockURLProtocol.handler = { [self] request in
            response(for: request, json: """
            {
              "name": "Old Server",
              "server_id": "server-1",
              "version": "1.0.0",
              "pairing_required": false,
              "pairing_available": false,
              "capability_version": 2,
              "capabilities": []
            }
            """)
        }

        do {
            _ = try await makeClient().serverInfo()
            XCTFail("Expected an unsupported server error")
        } catch let error as APIError {
            XCTAssertTrue(error.isUnsupportedServer)
            guard case let .unsupportedServer(capabilityVersion) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertEqual(capabilityVersion, 2)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testServerInfoRejectsMissingCapabilityVersion() async {
        MockURLProtocol.handler = { [self] request in
            response(for: request, json: """
            {
              "name": "Old Server",
              "server_id": "server-1",
              "version": "1.0.0",
              "pairing_required": false,
              "pairing_available": false,
              "capabilities": []
            }
            """)
        }

        do {
            _ = try await makeClient().serverInfo()
            XCTFail("Expected an unsupported server error")
        } catch let error as APIError {
            XCTAssertTrue(error.isUnsupportedServer)
            guard case let .unsupportedServer(capabilityVersion) = error else {
                return XCTFail("Unexpected error: \(error)")
            }
            XCTAssertNil(capabilityVersion)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testServerInfoAcceptsCapabilityVersionAtFloor() async throws {
        MockURLProtocol.handler = { [self] request in
            response(for: request, json: """
            {
              "name": "Supported Server",
              "server_id": "server-1",
              "version": "2.4.0",
              "pairing_required": false,
              "pairing_available": false,
              "capability_version": 3,
              "capabilities": [],
              "audio_capabilities": {"containers": [], "codecs": []}
            }
            """)
        }

        let info = try await makeClient().serverInfo()
        XCTAssertEqual(info.capabilityVersion, 3)
    }
}
