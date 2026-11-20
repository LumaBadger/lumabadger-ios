import Foundation

public enum DownloadState: String, Codable, Sendable, CaseIterable {
    case pending
    case downloading
    case paused
    case completed
    case failed

    public var isActive: Bool {
        self == .pending || self == .downloading
    }

    public var canPlay: Bool {
        self == .completed
    }
}

/// A media file tracked by the offline download registry.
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
        resumeData: Data? = nil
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
    }

    public var progress: Double {
        guard totalBytes > 0 else { return state == .completed ? 1 : 0 }
        return min(max(Double(downloadedBytes) / Double(totalBytes), 0), 1)
    }

    public var localURL: URL? {
        localPath.map { URL(fileURLWithPath: $0) }
    }

    public var fileExtension: String {
        (name as NSString).pathExtension.lowercased()
    }

    /// Whether the downloaded original can be opened by AVFoundation.
    public var supportsOfflinePlayback: Bool {
        switch kind {
        case .video:
            return ["mp4", "m4v", "mov"].contains(fileExtension)
        case .audio:
            return ["m4a", "mp3", "wav", "aif", "aiff", "caf", "alac"].contains(fileExtension)
        default:
            return false
        }
    }

    /// A downloaded file that can actually be opened right now.
    public var playableLocalURL: URL? {
        guard state.canPlay, let url = localURL,
              FileManager.default.fileExists(atPath: url.path) else {
            return nil
        }
        return url
    }
}
