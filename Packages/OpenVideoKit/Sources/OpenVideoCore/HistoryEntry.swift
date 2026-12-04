import Foundation

/// The media category a play-history entry refers to.
public enum HistoryKind: String, Codable, Hashable, Sendable {
    case video
    case audio
    case other

    public init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = HistoryKind(rawValue: raw) ?? .other
    }
}

/// A play-history entry returned by `GET /api/v1/history`.
public struct HistoryEntry: Identifiable, Codable, Hashable, Sendable {
    public var mediaID: String
    public var name: String?
    public var kind: HistoryKind
    public var available: Bool
    public var positionSeconds: Double
    public var durationSeconds: Double
    public var updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case mediaID = "mediaId"
        case name
        case kind
        case available
        case positionSeconds
        case durationSeconds
        case updatedAt
    }

    public var id: String { mediaID }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.mediaID = try container.decode(String.self, forKey: .mediaID)
        self.name = try container.decode(String?.self, forKey: .name)
        self.kind = try container.decode(HistoryKind.self, forKey: .kind)
        self.available = try container.decode(Bool.self, forKey: .available)
        self.positionSeconds = try container.decode(Double.self, forKey: .positionSeconds)
        self.durationSeconds = try container.decode(Double.self, forKey: .durationSeconds)
        self.updatedAt = try container.decode(Date.self, forKey: .updatedAt)
    }

    public init(
        mediaID: String,
        name: String? = nil,
        kind: HistoryKind,
        available: Bool,
        positionSeconds: Double,
        durationSeconds: Double,
        updatedAt: Date
    ) {
        self.mediaID = mediaID
        self.name = name
        self.kind = kind
        self.available = available
        self.positionSeconds = positionSeconds
        self.durationSeconds = durationSeconds
        self.updatedAt = updatedAt
    }

    public var progressFraction: Double {
        guard durationSeconds > 0 else { return 0 }
        return min(max(positionSeconds / durationSeconds, 0), 1)
    }

    public var isCompleted: Bool {
        ResumePolicy.decision(position: positionSeconds, duration: durationSeconds) == .completed
    }
}

/// The response to `PUT /api/v1/history/{media_id}`.
public struct PlaybackProgressResponse: Codable, Hashable, Sendable {
    public var mediaID: String
    public var positionSeconds: Double
    public var durationSeconds: Double
    public var completed: Bool
    public var updatedAt: Date

    private enum CodingKeys: String, CodingKey {
        case mediaID = "mediaId"
        case positionSeconds
        case durationSeconds
        case completed
        case updatedAt
    }

    public init(
        mediaID: String,
        positionSeconds: Double,
        durationSeconds: Double,
        completed: Bool,
        updatedAt: Date
    ) {
        self.mediaID = mediaID
        self.positionSeconds = positionSeconds
        self.durationSeconds = durationSeconds
        self.completed = completed
        self.updatedAt = updatedAt
    }
}
