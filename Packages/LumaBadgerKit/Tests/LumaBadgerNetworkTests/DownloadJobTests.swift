import Foundation
import XCTest
@testable import LumaBadgerNetwork
import LumaBadgerCore

final class DownloadJobTests: XCTestCase {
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

    private func jobJSON(
        id: String,
        mediaID: String = "media-1",
        status: String,
        profile: String = "h264_aac",
        fileExtension: String = "mp4",
        progress: Double? = nil,
        sizeBytes: Int? = nil,
        errorCode: String? = nil,
        errorMessage: String? = nil,
        createdAt: Int = 1_700_000_000,
        updatedAt: Int = 1_700_000_100,
        readyAt: Int? = nil,
        expiresAt: Int? = nil,
        fileURL: String? = nil
    ) -> String {
        func intOrNull(_ value: Int?) -> String { value.map { String($0) } ?? "null" }
        func doubleOrNull(_ value: Double?) -> String { value.map { String($0) } ?? "null" }
        func stringOrNull(_ value: String?) -> String { value.map { "\"\($0)\"" } ?? "null" }
        return """
        {
          "id": "\(id)",
          "media_id": "\(mediaID)",
          "status": "\(status)",
          "profile": "\(profile)",
          "extension": "\(fileExtension)",
          "progress": \(doubleOrNull(progress)),
          "size_bytes": \(intOrNull(sizeBytes)),
          "error_code": \(stringOrNull(errorCode)),
          "error_message": \(stringOrNull(errorMessage)),
          "created_at": \(createdAt),
          "updated_at": \(updatedAt),
          "ready_at": \(intOrNull(readyAt)),
          "expires_at": \(intOrNull(expiresAt)),
          "file_url": \(stringOrNull(fileURL))
        }
        """
    }

    func testCreateJobSendsMediaQualityAndCapabilities() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/api/v1/downloads")
            let body = try XCTUnwrap(self.bodyData(from: request))
            let object = try XCTUnwrap(
                JSONSerialization.jsonObject(with: body) as? [String: Any]
            )
            XCTAssertEqual(object["media_id"] as? String, "media-1")
            XCTAssertEqual(object["quality"] as? String, "1080p")
            let capabilities = try XCTUnwrap(object["client_capabilities"] as? [String: [String]])
            XCTAssertTrue(capabilities["video_codecs"]?.contains("h264") == true)
            XCTAssertTrue(capabilities["containers"]?.contains("mp4") == true)
            return self.respond(
                request,
                status: 202,
                json: self.jobJSON(
                    id: "job-1",
                    status: "converting",
                    progress: 0.42,
                    sizeBytes: 1_048_576,
                    readyAt: nil,
                    expiresAt: 1_700_000_000
                )
            )
        }

        let job = try await makeClient().createDownloadJob(mediaID: "media-1", quality: .p1080)

        XCTAssertEqual(job.id, "job-1")
        XCTAssertEqual(job.mediaID, "media-1")
        XCTAssertEqual(job.status, .converting)
        XCTAssertEqual(job.profile, "h264_aac")
        XCTAssertEqual(job.fileExtension, "mp4")
        XCTAssertEqual(job.progress ?? -1, 0.42, accuracy: 0.0001)
        XCTAssertEqual(job.sizeBytes, 1_048_576)
        XCTAssertEqual(job.expiresAt, Date(timeIntervalSince1970: 1_700_000_000))
    }

    func testCreateJobDecodesReusedActiveJobFromStatus200() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "POST")
            XCTAssertEqual(request.url?.path, "/api/v1/downloads")
            let body = try XCTUnwrap(self.bodyData(from: request))
            let object = try XCTUnwrap(
                JSONSerialization.jsonObject(with: body) as? [String: Any]
            )
            XCTAssertEqual(object["media_id"] as? String, "media-1")
            return self.respond(
                request,
                status: 200,
                headers: ["Location": "/api/v1/downloads/job-existing"],
                json: self.jobJSON(
                    id: "job-existing",
                    status: "converting",
                    progress: 0.25,
                    sizeBytes: 524_288,
                    readyAt: nil,
                    expiresAt: 1_700_000_000
                )
            )
        }

        let job = try await makeClient().createDownloadJob(mediaID: "media-1")

        XCTAssertEqual(job.id, "job-existing")
        XCTAssertEqual(job.mediaID, "media-1")
        XCTAssertEqual(job.status, .converting)
        XCTAssertEqual(job.progress ?? -1, 0.25, accuracy: 0.0001)
        XCTAssertEqual(job.sizeBytes, 524_288)
        XCTAssertEqual(job.expiresAt, Date(timeIntervalSince1970: 1_700_000_000))
    }

    func testOriginalQualityOmitsQualityFromRequest() async throws {
        MockURLProtocol.handler = { request in
            let body = try XCTUnwrap(self.bodyData(from: request))
            let object = try XCTUnwrap(
                JSONSerialization.jsonObject(with: body) as? [String: Any]
            )
            XCTAssertEqual(object["media_id"] as? String, "media-1")
            XCTAssertNil(object["quality"])
            return self.respond(
                request,
                status: 202,
                json: self.jobJSON(id: "job-1", status: "queued")
            )
        }

        let job = try await makeClient().createDownloadJob(mediaID: "media-1", quality: nil)

        XCTAssertEqual(job.status, .queued)
    }

    func testJobStatusDecodesReadyTimestampsAndFileURL() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.httpMethod, "GET")
            XCTAssertEqual(request.url?.path, "/api/v1/downloads/job-2")
            return self.respond(
                request,
                json: self.jobJSON(
                    id: "job-2",
                    status: "ready",
                    progress: 1,
                    sizeBytes: 2_048,
                    readyAt: 1_700_000_200,
                    expiresAt: 1_700_000_300,
                    fileURL: "/api/v1/downloads/job-2/file"
                )
            )
        }

        let job = try await makeClient().downloadJob(id: "job-2")

        XCTAssertEqual(job.id, "job-2")
        XCTAssertEqual(job.status, .ready)
        XCTAssertEqual(job.progress, 1)
        XCTAssertEqual(job.sizeBytes, 2_048)
        XCTAssertEqual(job.readyAt, Date(timeIntervalSince1970: 1_700_000_200))
        XCTAssertEqual(job.expiresAt, Date(timeIntervalSince1970: 1_700_000_300))
        XCTAssertEqual(job.fileURL?.relativeString, "/api/v1/downloads/job-2/file")
    }

    func testListDecodesEnvelopeAndFailureDetails() async throws {
        MockURLProtocol.handler = { request in
            XCTAssertEqual(request.url?.path, "/api/v1/downloads")
            return self.respond(
                request,
                json: """
                {
                  "items": [
                    \(self.jobJSON(id: "a", status: "queued")),
                    \(self.jobJSON(
                        id: "b",
                        status: "failed",
                        errorCode: "FFMPEG_UNAVAILABLE",
                        errorMessage: "ffmpeg is not installed"
                    ))
                  ],
                  "total": 2,
                  "offset": 0,
                  "limit": 200,
                  "has_more": false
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

    func testUnknownStatusFailsDecoding() async {
        MockURLProtocol.handler = { request in
            self.respond(request, json: self.jobJSON(id: "job-3", status: "paused"))
        }

        do {
            _ = try await makeClient().downloadJob(id: "job-3")
            XCTFail("Expected an unknown status to fail decoding")
        } catch let error as APIError {
            guard case .decodingFailed = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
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
                json: """
                {"error": {"code": "QUEUE_FULL", "message": "Queue full", "details": null}}
                """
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
                json: """
                {"error": {"code": "UNSUPPORTED_MEDIA", "message": "Cannot convert this file", "details": null}}
                """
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
                json: """
                {"error": {"code": "PROBE_FAILED", "message": "Could not analyze this file", "details": null}}
                """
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

    func testResponseRequiresProgressKey() async {
        MockURLProtocol.handler = { request in
            let json = self.jobJSON(id: "job-1", status: "queued")
                .replacingOccurrences(of: "\"progress\": null,", with: "")
            return self.respond(request, status: 202, json: json)
        }

        do {
            _ = try await makeClient().createDownloadJob(mediaID: "media-1")
            XCTFail("Expected a missing nullable field to fail decoding")
        } catch let error as APIError {
            guard case .decodingFailed = error else {
                return XCTFail("Unexpected error: \(error)")
            }
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testFFmpegUnavailableErrorSignalsReadinessLoss() async throws {
        MockURLProtocol.handler = { request in
            self.respond(
                request,
                status: 503,
                json: """
                {"error": {"code": "FFMPEG_UNAVAILABLE", "message": "ffmpeg is not installed", "details": null}}
                """
            )
        }

        do {
            _ = try await makeClient().createDownloadJob(mediaID: "media-1")
            XCTFail("Expected a conversion-unavailable error")
        } catch let error as DownloadJobError {
            XCTAssertEqual(error.status, 503)
            XCTAssertEqual(error.code, "FFMPEG_UNAVAILABLE")
            XCTAssertTrue(error.isConversionUnavailable)
            XCTAssertTrue(error.isConversionReadinessLost)
        }
    }

    func testDiskLowErrorSignalsReadinessLoss() async throws {
        MockURLProtocol.handler = { request in
            self.respond(
                request,
                status: 503,
                json: """
                {"error": {"code": "DISK_LOW", "message": "Not enough free disk space", "details": null}}
                """
            )
        }

        do {
            _ = try await makeClient().createDownloadJob(mediaID: "media-1")
            XCTFail("Expected a conversion-unavailable error")
        } catch let error as DownloadJobError {
            XCTAssertEqual(error.status, 503)
            XCTAssertEqual(error.code, "DISK_LOW")
            XCTAssertTrue(error.isConversionUnavailable)
            XCTAssertTrue(error.isConversionReadinessLost)
        }
    }

    func testQueueFullErrorDoesNotSignalReadinessLoss() async throws {
        MockURLProtocol.handler = { request in
            self.respond(
                request,
                status: 429,
                json: """
                {"error": {"code": "QUEUE_FULL", "message": "Queue full", "details": null}}
                """
            )
        }

        do {
            _ = try await makeClient().createDownloadJob(mediaID: "media-1")
            XCTFail("Expected a queue-full error")
        } catch let error as DownloadJobError {
            XCTAssertFalse(error.isConversionReadinessLost)
        }
    }

    func testReadinessLossRecognizesOnlyReadinessCodes() {
        XCTAssertTrue(ConversionReadiness.isReadinessLoss(code: "FFMPEG_UNAVAILABLE"))
        XCTAssertTrue(ConversionReadiness.isReadinessLoss(code: "DISK_LOW"))
        XCTAssertFalse(ConversionReadiness.isReadinessLoss(code: "QUEUE_FULL"))
        XCTAssertFalse(ConversionReadiness.isReadinessLoss(code: "EXPIRED"))
        XCTAssertFalse(ConversionReadiness.isReadinessLoss(code: nil))
    }
}
