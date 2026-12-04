import Foundation

/// A configured media source exposed by `GET /api/v1/sources`.
public struct MediaSource: Identifiable, Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var readOnly: Bool

    public init(id: String, name: String, readOnly: Bool) {
        self.id = id
        self.name = name
        self.readOnly = readOnly
    }
}

/// The shared paginated browse envelope returned by every browse endpoint.
///
/// The server serializes snake_case keys; the network decoder applies
/// `convertFromSnakeCase`, so the acronym properties use the already-converted
/// key names below.
public struct BrowseListing: Codable, Hashable, Sendable {
    public var path: String
    public var parentPath: String?
    public var sourceID: String?
    public var directoryID: String?
    public var items: [MediaItem]
    public var total: Int
    public var offset: Int
    public var limit: Int?
    public var hasMore: Bool

    public init(
        path: String,
        parentPath: String? = nil,
        sourceID: String? = nil,
        directoryID: String? = nil,
        items: [MediaItem],
        total: Int = 0,
        offset: Int = 0,
        limit: Int? = nil,
        hasMore: Bool = false
    ) {
        self.path = path
        self.parentPath = parentPath
        self.sourceID = sourceID
        self.directoryID = directoryID
        self.items = items
        self.total = total
        self.offset = offset
        self.limit = limit
        self.hasMore = hasMore
    }

    private enum CodingKeys: String, CodingKey {
        case path
        case parentPath
        case sourceID = "sourceId"
        case directoryID = "directoryId"
        case items
        case total
        case offset
        case limit
        case hasMore
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.path = try container.decode(String.self, forKey: .path)
        self.parentPath = try container.decode(String?.self, forKey: .parentPath)
        self.sourceID = try container.decode(String?.self, forKey: .sourceID)
        self.directoryID = try container.decode(String?.self, forKey: .directoryID)
        self.items = try container.decode([MediaItem].self, forKey: .items)
        self.total = try container.decode(Int.self, forKey: .total)
        self.offset = try container.decode(Int.self, forKey: .offset)
        self.limit = try container.decode(Int?.self, forKey: .limit)
        self.hasMore = try container.decode(Bool.self, forKey: .hasMore)
    }

    public var folders: [MediaItem] {
        items.filter { $0.kind == .folder }
    }

    public var playableItems: [MediaItem] {
        items.filter(\.isPlayable)
    }

    public var imageItems: [MediaItem] {
        items.filter(\.isImage)
    }
}
