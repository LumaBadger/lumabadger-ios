import Foundation
import XCTest
@testable import OpenVideoNetwork
import OpenVideoCore

final class DownloadJobTests: XCTestCase {
    private func makeClient() -> OpenVideoAPIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [MockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        return OpenVideoAPIClient(
            configuration: APIConfiguration(
                baseURL: URL(string: "http://127.0.0.1:8080")!,
                token: "secret-token"
            ),
            session: session
        )
    }

    private func respond(
        _ request: URLRequest,
        status: Int = 200,
        headers: [String: String] = [:],
        json: String
    ) -> (HTTPURLResponse, Data) {
        var fields = headers
        fields["Content-Type"] = "application/json"
        let response = HTTPURLResponse(
            url: request.url!,
            statusCode: status,
            httpVersion: "HTTP/1.1",
            headerFields: fields
        )!
        return (response, Data(json.utf8))
    }

    private func bodyData(from request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }

        stream.open()
        defer { stream.close() }

        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4096)
        while true {
            let count = stream.read(&buffer, maxLength: buffer.count)
            guard count > 0 else { break }
            data.append(buffer, count: count)
        }
        return data
    }

    func testCreateJobSendsMediaAndQuality() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/api/v1/downloads")
            let body = try XCTUnwrap(self.bodyData(from: request))
            let object = try XCTUnwrap(
                JSONSerialization.jsonObject(with: body) as? [String: Any]
            )
            XCTAssertEqual(object["media_id"] as? String, "media-1")
            XCTAssertEqual(object["quality"] as? String, "high")
            return self.respond(
                request,
                status: 202,
                json: """
                {
                  "job_id": "job-1",
                  "media_id": "media-1",
                  "status": "converting",
                  "progress": 42,
                  "size_bytes": 1048576,
                  "expires_at": 1700000000,
                  "artifact_extension": "mp4"
                }
                """
            )
        }

        let job = try await makeClient().createDownloadJob(mediaID: "media-1", quality: .high)

        XCTAssertEqual(job.id, "job-1")
        XCTAssertEqual(job.mediaID, "media-1")
        XCTAssertEqual(job.status, .converting)
        XCTAssertEqual(job.progress, 0.42, accuracy: 0.0001)
        XCTAssertEqual(job.sizeBytes, 1_048_576)
        XCTAssertEqual(job.expiresAt, Date(timeIntervalSince1970: 1_700_000_000))
        XCTAssertEqual(job.artifactExtension, "mp4")
    }

    func testOriginalQualityOmitsQualityFromRequest() async throws {
        MockURLProtocol.handler = { request in
            let body = try XCTUnwrap(self.bodyData(from: request))
            let object = try XCTUnwrap(
                JSONSerialization.jsonObject(with: body) as? [String: Any]
            )
            XCTAssertEqual(object["media_id"] as? String, "media-1")
            XCTAssertNil(object["quality"])
            return self.respond(request, json: #"{"job_id":"job-1","status":"queued"}"#)
        }

        let job = try await makeClient().createDownloadJob(mediaID: "media-1", quality: nil)

        XCTAssertEqual(job.status, .queued)
    }

    func testStatusUsesIDFallbackAndISOExpiry() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.path, "/api/v1/downloads/job-2")
            return self.respond(
                request,
                json: """
                {
                  "id": "job-2",
                  "status": "ready",
                  "progress": 100,
                  "size": 2048,
                  "expiresAt": "2026-01-01T00:00:00Z",
                  "filename": "converted.mkv"
                }
                """
            )
        }

        let job = try await makeClient().downloadJob(id: "job-2")

        XCTAssertEqual(job.id, "job-2")
        XCTAssertEqual(job.status, .ready)
        XCTAssertEqual(job.progress, 1)
        XCTAssertEqual(job.sizeBytes, 2_048)
        XCTAssertEqual(job.expiresAt, ISO8601DateFormatter().date(from: "2026-01-01T00:00:00Z"))
        XCTAssertEqual(job.artifactExtension, "mkv")
    }

    func testListDecodesEnvelopeAndFailureDetails() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/v1/downloads")
            return self.respond(
                request,
                json: """
                {
                  "jobs": [
                    {"job_id": "a", "status": "queued"},
                    {
                      "job_id": "b",
                      "status": "failed",
                      "error_code": "FFMPEG_UNAVAILABLE",
                      "message": "ffmpeg is not installed"
                    }
                  ]
                }
                """
            )
        }

        let jobs = try await makeClient().downloadJobs()

        XCTAssertEqual(jobs.map(\.id), ["a", "b"])
        XCTAssertEqual(jobs[1].status, .failed)
        XCTAssertEqual(jobs[1].errorCode, "FFMPEG_UNAVAILABLE")
        XCTAssertEqual(jobs[1].errorMessage, "ffmpeg is not installed")
    }

    func testFileRequestTargetsArtifactEndpoint() throws {
        let request = try makeClient().downloadJobFileRequest(id: "job-1")

        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.url?.path, "/api/v1/downloads/job-1/file")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer secret-token")
    }

    func testAcknowledgeAndCancelUseExpectedMethods() async throws {
        MockURLProtocol.handler = { request in
            if request.httpMethod == "POST" {
                XCTAssertEqual(request.url?.path, "/api/v1/downloads/job-1/acknowledge")
            } else {
                XCTAssertEqual(request.httpMethod, "DELETE")
                XCTAssertEqual(request.url?.path, "/api/v1/downloads/job-1")
            }
            return self.respond(request, status: 204, json: "")
        }

        let client = makeClient()
        try await client.acknowledgeDownloadJob(id: "job-1")
        try await client.cancelDownloadJob(id: "job-1")
    }

    func testQueueFullErrorIncludesRetryAfter() async throws {
        MockURLProtocol.handler = { request in
            self.respond(
                request,
                status: 429,
                headers: ["Retry-After": "10"],
                json: #"{"code":"QUEUE_FULL","message":"Queue full"}"#
            )
        }

        do {
            _ = try await makeClient().createDownloadJob(mediaID: "media-1")
            XCTFail("Expected a queue-full error")
        } catch let error as DownloadJobError {
            XCTAssertEqual(error.status, 429)
            XCTAssertEqual(error.code, "QUEUE_FULL")
            XCTAssertEqual(error.retryAfter, 10)
            XCTAssertTrue(error.isQueueFull)
            XCTAssertEqual(error.errorDescription, "Queue full")
        }
    }

    func testUnsupportedMediaError() async throws {
        MockURLProtocol.handler = { request in
            self.respond(
                request,
                status: 415,
                json: #"{"code":"UNSUPPORTED_MEDIA","message":"Cannot convert this file"}"#
            )
        }

        do {
            _ = try await makeClient().createDownloadJob(mediaID: "media-1")
            XCTFail("Expected an unsupported-media error")
        } catch let error as DownloadJobError {
            XCTAssertTrue(error.isUnsupportedMedia)
            XCTAssertFalse(error.isQueueFull)
            XCTAssertEqual(error.code, "UNSUPPORTED_MEDIA")
        }
    }

    func testUnprocessableMediaError() async throws {
        MockURLProtocol.handler = { request in
            self.respond(
                request,
                status: 422,
                json: #"{"code":"PROBE_FAILED","message":"Could not analyze this file"}"#
            )
        }

        do {
            _ = try await makeClient().createDownloadJob(mediaID: "media-1")
            XCTFail("Expected an unprocessable-media error")
        } catch let error as DownloadJobError {
            XCTAssertTrue(error.isUnprocessableMedia)
            XCTAssertFalse(error.isUnsupportedMedia)
            XCTAssertFalse(error.isQueueFull)
            XCTAssertEqual(error.code, "PROBE_FAILED")
        }
    }
}
