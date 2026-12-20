import Foundation

public struct DownloadFailure: Equatable, Sendable {
    public let message: String
    public let code: String
    public let isRetryable: Bool

    public init(message: String, code: String, isRetryable: Bool) {
        self.message = message
        self.code = code
        self.isRetryable = isRetryable
    }
}

public struct DownloadFailureError: LocalizedError, Sendable {
    public let failure: DownloadFailure

    public init(_ failure: DownloadFailure) {
        self.failure = failure
    }

    public var errorDescription: String? {
        failure.message
    }
}

public enum DownloadFailureClassifier {
    public static func classify(_ error: Error, statusCode: Int? = nil) -> DownloadFailure {
        if let statusCode, let failure = failure(forStatus: statusCode) {
            return failure
        }

        let nsError = error as NSError
        if isOutOfSpace(nsError) {
            return storageFailure
        }

        if let urlError = error as? URLError {
            switch urlError.code {
            case .notConnectedToInternet:
                return DownloadFailure(
                    message: "No internet connection. Reconnect, then try again.",
                    code: "OFFLINE",
                    isRetryable: true
                )
            case .networkConnectionLost:
                return DownloadFailure(
                    message: "The network connection was interrupted. Try again.",
                    code: "NETWORK_LOST",
                    isRetryable: true
                )
            case .timedOut:
                return DownloadFailure(
                    message: "The download timed out. Try again.",
                    code: "TIMEOUT",
                    isRetryable: true
                )
            case .dataNotAllowed, .internationalRoamingOff:
                return DownloadFailure(
                    message: "Downloads are not allowed on this network right now.",
                    code: "NETWORK_DISALLOWED",
                    isRetryable: true
                )
            case .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed:
                return DownloadFailure(
                    message: "Could not reach the server. Check the connection and try again.",
                    code: "UNREACHABLE",
                    isRetryable: true
                )
            case .secureConnectionFailed, .serverCertificateHasBadDate,
                 .serverCertificateUntrusted, .serverCertificateHasUnknownRoot,
                 .serverCertificateNotYetValid, .clientCertificateRejected,
                 .clientCertificateRequired:
                return DownloadFailure(
                    message: "The server's secure connection could not be verified.",
                    code: "TLS_FAILED",
                    isRetryable: false
                )
            case .cancelled:
                return DownloadFailure(
                    message: "The download was canceled.",
                    code: "CANCELLED",
                    isRetryable: true
                )
            default:
                break
            }
        }

        return DownloadFailure(
            message: error.localizedDescription,
            code: "DOWNLOAD_FAILED",
            isRetryable: true
        )
    }

    public static var storageFailure: DownloadFailure {
        DownloadFailure(
            message: DownloadStoragePolicy.insufficientStorageMessage,
            code: "INSUFFICIENT_STORAGE",
            isRetryable: true
        )
    }

    private static func failure(forStatus status: Int) -> DownloadFailure? {
        switch status {
        case 401:
            return DownloadFailure(
                message: "The server rejected the download. Pair with the server again.",
                code: "AUTH_REQUIRED",
                isRetryable: false
            )
        case 403:
            return DownloadFailure(
                message: "The server denied access to this file. The server owner may need to "
                    + "grant the server Full Disk Access on macOS.",
                code: "ACCESS_DENIED",
                isRetryable: false
            )
        case 404:
            return DownloadFailure(
                message: "This file is no longer available on the server.",
                code: "NOT_FOUND",
                isRetryable: false
            )
        case 408:
            return DownloadFailure(
                message: "The server timed out preparing the download. Try again.",
                code: "TIMEOUT",
                isRetryable: true
            )
        case 429:
            return DownloadFailure(
                message: "The server is busy or has reached its download limit. Try again shortly.",
                code: "RATE_LIMITED",
                isRetryable: true
            )
        case 507:
            return DownloadFailure(
                message: "The server does not have enough free space to prepare this file.",
                code: "SERVER_STORAGE_FULL",
                isRetryable: false
            )
        case 500...599:
            return DownloadFailure(
                message: "The server could not complete the download. Try again.",
                code: "SERVER_ERROR",
                isRetryable: true
            )
        default:
            return nil
        }
    }

    private static func isOutOfSpace(_ error: NSError) -> Bool {
        if error.domain == NSCocoaErrorDomain, error.code == NSFileWriteOutOfSpaceError {
            return true
        }
        if error.domain == NSPOSIXErrorDomain, error.code == Int(POSIXErrorCode.ENOSPC.rawValue) {
            return true
        }
        return false
    }
}

public enum DownloadStoragePolicy {
    public static let reserveBytes: Int64 = 250 * 1024 * 1024

    public static let insufficientStorageMessage =
        "Not enough free space on this device. Free up storage, then retry."

    public static func requiredBytes(expectedBytes: Int64, alreadyDownloaded: Int64 = 0) -> Int64 {
        max(expectedBytes - max(alreadyDownloaded, 0), 0) + reserveBytes
    }

    public static func allowsDownload(
        expectedBytes: Int64?,
        alreadyDownloaded: Int64 = 0,
        availableBytes: Int64?
    ) -> Bool {
        guard let availableBytes else { return true }
        let expected = max(expectedBytes ?? 0, 0)
        guard expected > 0 else { return availableBytes >= reserveBytes }
        return availableBytes >= requiredBytes(
            expectedBytes: expected,
            alreadyDownloaded: alreadyDownloaded
        )
    }
}

/// A successful transport can still deliver an HTTP error document. For a
/// resumed task URLSession hands us the assembled file, including its prefix.
enum DownloadResponseValidator {
    static func validate(_ response: URLResponse?, fileSize: Int64, expectedSize: Int64) throws {
        guard let http = response as? HTTPURLResponse, [200, 206].contains(http.statusCode) else {
            throw URLError(.badServerResponse)
        }
        let mime = http.mimeType?.lowercased() ?? ""
        guard mime.hasPrefix("audio/") || mime.hasPrefix("video/") || mime == "application/octet-stream" else {
            throw URLError(.cannotDecodeContentData)
        }
        let sizeError = DownloadFailureError(DownloadFailure(
            message: "The downloaded file did not match the size the server reported.",
            code: "SIZE_MISMATCH", isRetryable: true
        ))
        guard fileSize > 0, expectedSize <= 0 || fileSize == expectedSize else { throw sizeError }
        let range = http.value(forHTTPHeaderField: "Content-Range")
        var bodySize = fileSize
        if http.statusCode == 206 {
            guard let range, range.hasPrefix("bytes "),
                  let parts = range.dropFirst(6).wholeMatch(of: /([0-9]+)-([0-9]+)\/([0-9]+)/),
                  let start = Int64(parts.1), let end = Int64(parts.2),
                  let total = Int64(parts.3), total == fileSize,
                  start <= end, end == total - 1 else { throw sizeError }
            bodySize = fileSize - start
        } else if range != nil {
            throw sizeError
        }
        if let length = http.value(forHTTPHeaderField: "Content-Length"), Int64(length) != bodySize {
            throw sizeError
        }
    }
}
