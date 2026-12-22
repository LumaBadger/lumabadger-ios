import Foundation
import XCTest
@testable import LumaBadgerNetwork

/// Contract v11.5.1 widened the shared `Forbidden` response: a `403` may now
/// report an operating-system privacy denial on macOS (for example a
/// launchd-started server that cannot read `~/Movies` because it was never
/// granted Full Disk Access) instead of a loopback, remote-access, or
/// path-sandbox violation.
final class ForbiddenAccessTests: XCTestCase {
    private func makeClient(token: String? = "secret-token") -> LumaBadgerAPIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        return LumaBadgerAPIClient(
            configuration: APIConfiguration(
                baseURL: URL(string: "http://127.0.0.1:8080")!,
                token: token
            ),
            session: session
        )
    }

    private func response(
        for request: URLRequest,
        status: Int,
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

    func testForbiddenErrorSurfacesServerPrivacyMessage() {
        let error = APIError.http(
            status: 403,
            code: "permission_denied",
            message: "lumabadger-server cannot read /Users/jesse/Movies because macOS denied access. "
                + "Grant Full Disk Access to lumabadger-server and try again.",
            details: nil,
            retryAfter: nil
        )

        XCTAssertTrue(error.isForbidden)
        XCTAssertFalse(error.isUnauthorized)
        XCTAssertEqual(error.message, "lumabadger-server cannot read /Users/jesse/Movies because "
            + "macOS denied access. Grant Full Disk Access to lumabadger-server and try again.")
        XCTAssertEqual(
            error.localizedDescription,
            "lumabadger-server cannot read /Users/jesse/Movies because macOS denied access. "
                + "Grant Full Disk Access to lumabadger-server and try again."
        )
    }

    func testForbiddenErrorWithoutMessageDescribesAccessDenial() throws {
        let error = APIError.http(
            status: 403,
            code: nil,
            message: nil,
            details: nil,
            retryAfter: nil
        )

        XCTAssertTrue(error.isForbidden)
        XCTAssertNil(error.message)
        let description = try XCTUnwrap(error.localizedDescription)
        XCTAssertTrue(description.contains("denied access"))
        XCTAssertFalse(description.contains("Pairing"))
    }

    func testUnauthorizedErrorStillDescribesPairing() {
        let error = APIError.http(
            status: 401,
            code: "unauthorized",
            message: nil,
            details: nil,
            retryAfter: nil
        )

        XCTAssertTrue(error.isUnauthorized)
        XCTAssertFalse(error.isForbidden)
        XCTAssertEqual(
            error.localizedDescription,
            "Pairing failed or the device token is no longer valid."
        )
    }

    func testBrowseForbiddenSurfacesServerPrivacyMessage() async {
        MockURLProtocol.handler = { request in
            self.response(
                for: request,
                status: 403,
                json: """
                {"error":{"code":"permission_denied",\
                "message":"lumabadger-server cannot read /Users/jesse/Movies because macOS denied \
                access. Grant Full Disk Access to lumabadger-server and try again.",\
                "details":null}}
                """
            )
        }

        do {
            _ = try await makeClient().browse(path: "/Movies")
            XCTFail("Expected the browse request to fail")
        } catch let error as APIError {
            XCTAssertTrue(error.isForbidden)
            XCTAssertEqual(
                error.localizedDescription,
                "lumabadger-server cannot read /Users/jesse/Movies because macOS denied access. "
                    + "Grant Full Disk Access to lumabadger-server and try again."
            )
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testDownloadJobErrorForbiddenDescribesAccessDenial() {
        let error = DownloadJobError(status: 403, code: "permission_denied", message: nil)

        XCTAssertEqual(
            error.errorDescription,
            "The server denied access to this file. The server owner may need to "
                + "grant the server Full Disk Access on macOS."
        )
    }

    func testDownloadJobErrorPrefersServerMessage() {
        let error = DownloadJobError(
            status: 403,
            code: "permission_denied",
            message: "lumabadger-server needs Full Disk Access to read this file."
        )

        XCTAssertEqual(
            error.errorDescription,
            "lumabadger-server needs Full Disk Access to read this file."
        )
    }
}
