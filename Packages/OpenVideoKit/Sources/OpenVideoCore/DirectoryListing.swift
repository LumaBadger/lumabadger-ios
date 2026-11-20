import Foundation

/// The contents of one directory in the server's virtual file tree.
public struct DirectoryListing: Codable, Hashable, Sendable {
    public var path: String
    public var parentPath: String?
    public var items: [MediaItem]

    public init(path: String, parentPath: String?, items: [MediaItem]) {
        self.path = path
        self.parentPath = parentPath
        self.items = items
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
