import XCTest
@testable import OpenVideoStorage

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
