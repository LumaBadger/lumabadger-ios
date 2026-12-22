import XCTest
@testable import LumaBadgerStorage

final class DownloadSupportTests: XCTestCase {
    func testOfflineErrorIsRetryable() {
        let error = NSError(
            domain: NSURLErrorDomain,
            code: URLError.notConnectedToInternet.rawValue
        )
        let failure = DownloadFailureClassifier.classify(error)
        XCTAssertEqual(failure.code, "OFFLINE")
        XCTAssertTrue(failure.isRetryable)
    }

    func testRateLimitUsesServerCode() {
        let failure = DownloadFailureClassifier.classify(
            URLError(.badServerResponse),
            statusCode: 429
        )
        XCTAssertEqual(failure.code, "RATE_LIMITED")
        XCTAssertTrue(failure.isRetryable)
    }

    func testServerStorageFailureIsNotRetryable() {
        let failure = DownloadFailureClassifier.classify(
            URLError(.badServerResponse),
            statusCode: 507
        )
        XCTAssertEqual(failure.code, "SERVER_STORAGE_FULL")
        XCTAssertFalse(failure.isRetryable)
    }

    func testAuthorizationFailureIsNotRetryable() {
        let failure = DownloadFailureClassifier.classify(
            URLError(.userAuthenticationRequired),
            statusCode: 401
        )
        XCTAssertEqual(failure.code, "AUTH_REQUIRED")
        XCTAssertFalse(failure.isRetryable)
    }

    func testForbiddenDownloadIsAccessDeniedNotAnAuthorizationFailure() {
        let failure = DownloadFailureClassifier.classify(
            URLError(.userAuthenticationRequired),
            statusCode: 403
        )
        XCTAssertEqual(failure.code, "ACCESS_DENIED")
        XCTAssertFalse(failure.isRetryable)
        XCTAssertTrue(failure.message.contains("denied access"))
        XCTAssertFalse(failure.message.contains("Pair"))
    }

    func testDeviceStorageFailureIsClassified() {
        let error = NSError(domain: NSCocoaErrorDomain, code: NSFileWriteOutOfSpaceError)
        let failure = DownloadFailureClassifier.classify(error)
        XCTAssertEqual(failure.code, "INSUFFICIENT_STORAGE")
        XCTAssertTrue(failure.isRetryable)
    }

    func testUnknownErrorFallsBackToDescription() {
        let error = NSError(
            domain: "Example",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Something odd happened."]
        )
        let failure = DownloadFailureClassifier.classify(error)
        XCTAssertEqual(failure.code, "DOWNLOAD_FAILED")
        XCTAssertEqual(failure.message, "Something odd happened.")
    }

    func testUnavailableCapacityDoesNotBlockDownloads() {
        XCTAssertTrue(
            DownloadStoragePolicy.allowsDownload(
                expectedBytes: 5_000_000_000,
                availableBytes: nil
            )
        )
    }

    func testKnownSizeRequiresSpacePlusReserve() {
        let expected: Int64 = 1_000_000_000
        let required = DownloadStoragePolicy.requiredBytes(expectedBytes: expected)
        XCTAssertEqual(required, expected + DownloadStoragePolicy.reserveBytes)
        XCTAssertTrue(
            DownloadStoragePolicy.allowsDownload(
                expectedBytes: expected,
                availableBytes: required
            )
        )
        XCTAssertFalse(
            DownloadStoragePolicy.allowsDownload(
                expectedBytes: expected,
                availableBytes: required - 1
            )
        )
    }

    func testAlreadyDownloadedBytesReduceRequirement() {
        let required = DownloadStoragePolicy.requiredBytes(
            expectedBytes: 1_000_000_000,
            alreadyDownloaded: 900_000_000
        )
        XCTAssertEqual(required, 100_000_000 + DownloadStoragePolicy.reserveBytes)
    }

    func testUnknownSizeRequiresReserveOnly() {
        XCTAssertTrue(
            DownloadStoragePolicy.allowsDownload(
                expectedBytes: nil,
                availableBytes: DownloadStoragePolicy.reserveBytes
            )
        )
        XCTAssertFalse(
            DownloadStoragePolicy.allowsDownload(
                expectedBytes: nil,
                availableBytes: DownloadStoragePolicy.reserveBytes - 1
            )
        )
    }
}

extension DownloadSupportTests {
    func testDownloadValidatesResponseBeforeFilePublication() throws {
        func validate(_ code: Int, mime: String = "video/mp4", length: Int = 100,
                      range: String? = nil, size: Int64 = 100, expected: Int64 = 100) throws {
            var headers = ["Content-Type": mime, "Content-Length": String(length)]
            headers["Content-Range"] = range
            let response = HTTPURLResponse(url: URL(string: "https://example.org/file")!,
                                           statusCode: code, httpVersion: nil, headerFields: headers)
            try DownloadResponseValidator.validate(response, fileSize: size, expectedSize: expected)
        }
        try validate(200)
        try validate(200, mime: "application/octet-stream", expected: 0)
        try validate(206, mime: "audio/mp4", length: 60, range: "bytes 40-99/100")
        for code in [204, 302, 401, 403, 404, 409, 410, 416, 503] {
            XCTAssertThrowsError(try validate(code))
        }
        for mime in ["application/json", "text/html"] {
            XCTAssertThrowsError(try validate(200, mime: mime))
        }
        XCTAssertThrowsError(try validate(200, length: 10, size: 10))
        XCTAssertThrowsError(try validate(200, size: 10, expected: 0))
        XCTAssertThrowsError(try validate(200, range: "bytes 0-99/100"))
        XCTAssertThrowsError(try validate(206))
        for range in ["bytes 40-99/100", "bytes 0-98/100", "bytes 0-99/120", "invalid"] {
            XCTAssertThrowsError(try validate(206, range: range))
        }
    }
}
