import Foundation

/// A configured media source exposed by the server.
public struct MediaSource: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String

    public init(id: String, name: String) {
        self.id = id
        self.name = name
    }
}

/// One opaque-ID directory entry returned by a source browse request.
public struct SourceDirectoryEntry: Codable, Hashable, Sendable {
    public enum Kind: String, Codable, Sendable {
        case directory
        case video
        case audio
        case image
        case file
    }

    public var id: String
    public var name: String
    public var kind: Kind
    public var sizeBytes: Int64?
    public var modifiedAt: Date?

    public init(
        id: String,
        name: String,
        kind: Kind,
        sizeBytes: Int64? = nil,
        modifiedAt: Date? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.sizeBytes = sizeBytes
        self.modifiedAt = modifiedAt
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case name
        case kind
        case sizeBytes
        case modifiedAt
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        name = try container.decode(String.self, forKey: .name)
        kind = try container.decode(Kind.self, forKey: .kind)
        sizeBytes = try container.decodeIfPresent(Int64.self, forKey: .sizeBytes)
        if let seconds = try? container.decodeIfPresent(Double.self, forKey: .modifiedAt) {
            modifiedAt = Date(timeIntervalSince1970: seconds)
        } else if let date = try? container.decodeIfPresent(Date.self, forKey: .modifiedAt) {
            modifiedAt = date
        } else {
            modifiedAt = nil
        }
    }

    public var mediaKind: MediaItem.Kind {
        switch kind {
        case .directory: return .folder
        case .video: return .video
        case .audio: return .audio
        case .image: return .image
        case .file:
            switch (name as NSString).pathExtension.lowercased() {
            case "mp4", "m4v", "mov", "mkv", "avi", "webm", "wmv", "asf": return .video
            case "mp3", "m4a", "aac", "flac", "wav", "aiff", "aif", "caf", "alac", "opus": return .audio
            case "jpg", "jpeg", "png", "heic", "heif", "gif", "webp": return .image
            default: return .other
            }
        }
    }

    public var mediaItem: MediaItem {
        MediaItem(
            id: id,
            name: name,
            path: name,
            kind: mediaKind,
            sizeBytes: sizeBytes,
            modifiedAt: modifiedAt
        )
    }
}

/// A paginated listing addressed by opaque source and directory identifiers.
public struct SourceDirectoryListing: Codable, Hashable, Sendable {
    public var sourceID: String
    public var directoryID: String
    public var entries: [SourceDirectoryEntry]
    public var nextCursor: String?

    public init(
        sourceID: String,
        directoryID: String,
        entries: [SourceDirectoryEntry],
        nextCursor: String? = nil
    ) {
        self.sourceID = sourceID
        self.directoryID = directoryID
        self.entries = entries
        self.nextCursor = nextCursor
    }

    public var items: [MediaItem] {
        entries.map(\.mediaItem)
    }

    private enum CodingKeys: String, CodingKey {
        case sourceID = "sourceId"
        case directoryID = "directoryId"
        case entries
        case nextCursor
    }
}
