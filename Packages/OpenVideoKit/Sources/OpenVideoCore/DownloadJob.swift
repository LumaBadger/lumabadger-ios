import Foundation

/// The server-side lifecycle of a conversion-and-download job.
public enum DownloadJobStatus: String, Codable, Sendable, CaseIterable {
    case queued
    case converting
    case ready
    case failed
    case canceled
    case expired
    case unknown

    public var isActive: Bool {
        switch self {
        case .queued, .converting: return true
        case .ready, .failed, .canceled, .expired, .unknown: return false
        }
    }

    public var isTerminal: Bool {
        switch self {
        case .failed, .canceled, .expired: return true
        case .queued, .converting, .ready, .unknown: return false
        }
    }
}

/// The output quality requested for a server-side conversion.
public enum DownloadQuality: String, Codable, Sendable, CaseIterable {
    case original
    case high
    case medium
    case low

    /// The value sent to the server. `nil` lets the server use the source
    /// quality (remuxing only when needed).
    public var serverValue: String? {
        self == .original ? nil : rawValue
    }
}

/// A conversion-and-download job as reported by the server.
public struct DownloadJob: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var mediaID: String?
    public var status: DownloadJobStatus
    public var progress: Double
    public var sizeBytes: Int64?
    public var expiresAt: Date?
    public var errorCode: String?
    public var errorMessage: String?
    public var artifactExtension: String?
    public var quality: DownloadQuality?
    public var createdAt: Date?

    public init(
        id: String,
        mediaID: String? = nil,
        status: DownloadJobStatus,
        progress: Double = 0,
        sizeBytes: Int64? = nil,
        expiresAt: Date? = nil,
        errorCode: String? = nil,
        errorMessage: String? = nil,
        artifactExtension: String? = nil,
        quality: DownloadQuality? = nil,
        createdAt: Date? = nil
    ) {
        self.id = id
        self.mediaID = mediaID
        self.status = status
        self.progress = progress
        self.sizeBytes = sizeBytes
        self.expiresAt = expiresAt
        self.errorCode = errorCode
        self.errorMessage = errorMessage
        self.artifactExtension = artifactExtension
        self.quality = quality
        self.createdAt = createdAt
    }
}
