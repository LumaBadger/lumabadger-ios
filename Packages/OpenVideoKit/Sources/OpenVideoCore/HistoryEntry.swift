import Foundation

public struct HistoryEntry: Identifiable, Codable, Hashable, Sendable {
    public var mediaID: String
    public var name: String
    public var kind: MediaItem.Kind
    public var positionSeconds: Double
    public var durationSeconds: Double?
    public var updatedAt: Date
    public var thumbnailPath: String?

    private enum CodingKeys: String, CodingKey {
        case mediaID = "mediaId"
        case name
        case kind
        case positionSeconds
        case durationSeconds
        case updatedAt
        case thumbnailPath
    }

    public var id: String { mediaID }

    public init(
        mediaID: String,
        name: String,
        kind: MediaItem.Kind,
        positionSeconds: Double,
        durationSeconds: Double?,
        updatedAt: Date,
        thumbnailPath: String? = nil
    ) {
        self.mediaID = mediaID
        self.name = name
        self.kind = kind
        self.positionSeconds = positionSeconds
        self.durationSeconds = durationSeconds
        self.updatedAt = updatedAt
        self.thumbnailPath = thumbnailPath
    }

    public var progressFraction: Double {
        guard let durationSeconds, durationSeconds > 0 else { return 0 }
        return min(max(positionSeconds / durationSeconds, 0), 1)
    }

    public var isCompleted: Bool {
        guard let durationSeconds else { return false }
        return ResumePolicy.decision(position: positionSeconds, duration: durationSeconds) == .completed
    }
}
