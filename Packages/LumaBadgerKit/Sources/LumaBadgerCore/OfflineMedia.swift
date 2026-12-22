import Foundation

public enum DownloadState: String, Codable, Sendable, CaseIterable {
    case pending
    case queued
    case converting
    case downloading
    case paused
    case completed
    case failed

    public var isActive: Bool {
        switch self {
        case .pending, .queued, .converting, .downloading: return true
        case .paused, .completed, .failed: return false
        }
    }

    public var canPlay: Bool {
        self == .completed
    }

    /// Whether the server is still preparing the artifact.
    public var isConverting: Bool {
        self == .queued || self == .converting
    }
}

/// A media file tracked by the offline download registry. A record either
/// downloads the server's original file directly or tracks a server-side
/// conversion job before downloading the converted artifact.
public struct OfflineMedia: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var kind: MediaItem.Kind
    public var state: DownloadState
    public var localPath: String?
    public var totalBytes: Int64
    public var downloadedBytes: Int64
    public var durationSeconds: Double?
    public var updatedAt: Date
    public var errorMessage: String?
    public var resumeData: Data?
    public var jobID: String?
    public var serverStatus: String?
    public var jobProgress: Double?
    public var expiresAt: Date?
    public var errorCode: String?
    public var acknowledged: Bool
    public var artifactExtension: String?
    public var requestedQuality: DownloadQuality?

    public init(
        id: String,
        name: String,
        kind: MediaItem.Kind,
        state: DownloadState = .pending,
        localPath: String? = nil,
        totalBytes: Int64 = 0,
        downloadedBytes: Int64 = 0,
        durationSeconds: Double? = nil,
        updatedAt: Date = Date(),
        errorMessage: String? = nil,
        resumeData: Data? = nil,
        jobID: String? = nil,
        serverStatus: String? = nil,
        jobProgress: Double? = nil,
        expiresAt: Date? = nil,
        errorCode: String? = nil,
        acknowledged: Bool = false,
        artifactExtension: String? = nil,
        requestedQuality: DownloadQuality? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.state = state
        self.localPath = localPath
        self.totalBytes = totalBytes
        self.downloadedBytes = downloadedBytes
        self.durationSeconds = durationSeconds
        self.updatedAt = updatedAt
        self.errorMessage = errorMessage
        self.resumeData = resumeData
        self.jobID = jobID
        self.serverStatus = serverStatus
        self.jobProgress = jobProgress
        self.expiresAt = expiresAt
        self.errorCode = errorCode
        self.acknowledged = acknowledged
        self.artifactExtension = artifactExtension
        self.requestedQuality = requestedQuality
    }

    /// Server media IDs are unique only within a server. Keep one reversible
    /// storage key for SQLite, URLSession task descriptions and file hashing.
    public static func storageID(serverID: String, mediaID: String) -> String {
        "ov1:" + Data(serverID.utf8).base64EncodedString() + ":" + mediaID
    }

    public static func owner(of id: String) -> String? {
        let fields = id.split(separator: ":", maxSplits: 2, omittingEmptySubsequences: false)
        guard fields.count == 3, fields[0] == "ov1", !fields[2].isEmpty,
              let data = Data(base64Encoded: String(fields[1])),
              let owner = String(data: data, encoding: .utf8), !owner.isEmpty else { return nil }
        return owner
    }

    public var serverID: String? { Self.owner(of: id) }

    public var mediaID: String {
        guard serverID != nil else { return id }
        return String(id.split(separator: ":", maxSplits: 2)[2])
    }

    public var progress: Double {
        if state.isConverting, let jobProgress {
            return min(max(jobProgress, 0), 1)
        }
        if totalBytes > 0 {
            return min(max(Double(downloadedBytes) / Double(totalBytes), 0), 1)
        }
        if let jobProgress {
            return min(max(jobProgress, 0), 1)
        }
        return state == .completed ? 1 : 0
    }

    public var localURL: URL? {
        localPath.map { URL(fileURLWithPath: $0) }
    }

    public var fileExtension: String {
        (name as NSString).pathExtension.lowercased()
    }

    /// The extension of the file that will actually be stored locally. A
    /// converted artifact may differ from the source name (for example MKV to
    /// MP4), so prefer the extension reported by the server.
    public var playbackExtension: String {
        (artifactExtension ?? fileExtension).lowercased()
    }

    /// Whether this record represents a server conversion job.
    public var isServerJob: Bool {
        jobID != nil
    }

    /// Whether the downloaded original (or converted artifact) can be opened by
    /// AVFoundation.
    public var supportsOfflinePlayback: Bool {
        switch kind {
        case .video:
            return ["mp4", "m4v", "mov"].contains(playbackExtension)
        case .audio:
            return ["m4a", "mp3", "wav", "aif", "aiff", "caf", "aac", "adts", "alac"].contains(playbackExtension)
        default:
            return false
        }
    }

    /// A downloaded file that can actually be opened right now.
    public var playableLocalURL: URL? {
        guard supportsOfflinePlayback, state.canPlay, let url = localURL,
              FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        return url
    }
}
