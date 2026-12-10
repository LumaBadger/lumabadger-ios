import Foundation

/// The closed lifecycle of a server-side conversion-and-download job.
public enum DownloadJobStatus: String, Codable, Hashable, Sendable, CaseIterable {
    case queued
    case converting
    case ready
    case failed
    case canceled
    case expired

    public var isActive: Bool {
        switch self {
        case .queued, .converting: return true
        case .ready, .failed, .canceled, .expired: return false
        }
    }

    public var isTerminal: Bool {
        switch self {
        case .failed, .canceled, .expired: return true
        case .queued, .converting, .ready: return false
        }
    }
}

/// The output quality requested for a server-side conversion.
public enum DownloadQuality: String, Codable, Sendable, CaseIterable {
    case original
    case p1080
    case p720
    case p480

    /// The value sent to the server. `nil` lets the server use the source
    /// quality (remuxing only when needed).
    public var serverValue: String? {
        switch self {
        case .original: return nil
        case .p1080: return "1080p"
        case .p720: return "720p"
        case .p480: return "480p"
        }
    }
}

/// A conversion-and-download job as reported by the server.
public struct DownloadJob: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var mediaID: String
    public var status: DownloadJobStatus
    public var profile: String
    public var fileExtension: String
    public var progress: Double?
    public var sizeBytes: Int64?
    public var errorCode: String?
    public var errorMessage: String?
    public var createdAt: Date
    public var updatedAt: Date
    public var readyAt: Date?
    public var expiresAt: Date?
    public var fileURL: URL?

    private enum CodingKeys: String, CodingKey {
        case id
        case mediaID = "mediaId"
        case status
        case profile
        case fileExtension = "extension"
        case progress
        case sizeBytes
        case errorCode
        case errorMessage
        case createdAt
        case updatedAt
        case readyAt
        case expiresAt
        case fileURL = "fileUrl"
    }

    public init(
        id: String,
        mediaID: String,
        status: DownloadJobStatus,
        profile: String,
        fileExtension: String,
        progress: Double? = nil,
        sizeBytes: Int64? = nil,
        errorCode: String? = nil,
        errorMessage: String? = nil,
        createdAt: Date,
        updatedAt: Date,
        readyAt: Date? = nil,
        expiresAt: Date? = nil,
        fileURL: URL? = nil
    ) {
        self.id = id
        self.mediaID = mediaID
        self.status = status
        self.profile = profile
        self.fileExtension = fileExtension
        self.progress = progress
        self.sizeBytes = sizeBytes
        self.errorCode = errorCode
        self.errorMessage = errorMessage
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.readyAt = readyAt
        self.expiresAt = expiresAt
        self.fileURL = fileURL
    }
}
