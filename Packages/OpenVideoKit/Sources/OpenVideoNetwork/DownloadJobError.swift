import Foundation

/// A structured error returned by the conversion-and-download endpoints.
/// Unlike `APIError`, this retains the server's machine-readable code and any
/// `Retry-After` hint so the UI can explain what happened and when to retry.
public struct DownloadJobError: Error, LocalizedError, Sendable {
    public let status: Int
    public let code: String?
    public let message: String?
    public let retryAfter: TimeInterval?

    public init(
        status: Int,
        code: String? = nil,
        message: String? = nil,
        retryAfter: TimeInterval? = nil
    ) {
        self.status = status
        self.code = code
        self.message = message
        self.retryAfter = retryAfter
    }

    public var isUnsupportedMedia: Bool { status == 415 }

    public var isUnprocessableMedia: Bool { status == 422 }

    public var isExpired: Bool { status == 410 || code == "EXPIRED" }

    public var isQueueFull: Bool {
        status == 429 && (code == nil || code == "QUEUE_FULL" || code == "DEVICE_LIMIT")
    }

    public var isConversionUnavailable: Bool {
        status == 503 && (code == nil || code == "FFMPEG_UNAVAILABLE" || code == "DISK_LOW")
    }

    /// Whether the server reported that offline conversion is no longer
    /// operational. The advertised download capabilities are stale in that
    /// case and need to be refreshed.
    public var isConversionReadinessLost: Bool {
        ConversionReadiness.isReadinessLoss(code: code)
    }

    public var errorDescription: String? {
        if let message, !message.isEmpty {
            return message
        }
        switch (status, code) {
        case (403, _):
            return "The server denied access to this file. The server owner may need to "
                + "grant the server Full Disk Access on macOS."
        case (415, _):
            return "The server cannot convert this file for offline playback."
        case (422, _):
            return "The server could not analyze this file for offline playback."
        case (410, _), (_, "EXPIRED"):
            return "The converted file is no longer available. Retry the conversion."
        case (_, "QUEUE_FULL"):
            return "The server's conversion queue is full. Try again shortly."
        case (_, "DEVICE_LIMIT"):
            return "This server has reached its conversion limit for this device."
        case (_, "FFMPEG_UNAVAILABLE"):
            return "This server cannot convert media right now."
        case (_, "DISK_LOW"):
            return "The server is low on storage and cannot convert this file."
        case (429, _):
            return "The server is busy. Try again shortly."
        case (503, _):
            return "The server is temporarily unavailable. Try again shortly."
        default:
            return "The server returned HTTP \(status)."
        }
    }
}
