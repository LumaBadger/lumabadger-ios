#if canImport(UIKit)
import Foundation
import Observation
import LumaBadgerCore
import LumaBadgerNetwork

enum BrowseLocation: Hashable, Codable, Sendable {
    case path(String)
    case source(id: String, name: String)
    case directory(id: String, name: String)
}

/// Loads one directory listing from the server and exposes it to SwiftUI.
@MainActor
@Observable
public final class BrowseViewModel {
    public private(set) var listing: BrowseListing?
    public private(set) var isLoading = false
    public private(set) var nextOffset: Int?
    public var errorMessage: String?
    public private(set) var historyEntries: [String: HistoryEntry] = [:]
    public private(set) var hasHistoryData = false

    private let client: LumaBadgerAPIClient
    private let location: BrowseLocation

    public init(client: LumaBadgerAPIClient, path: String) {
        self.client = client
        self.location = .path(path)
    }

    init(client: LumaBadgerAPIClient, location: BrowseLocation) {
        self.client = client
        self.location = location
    }

    public var path: String {
        switch location {
        case let .path(path):
            return path
        case let .source(_, name), let .directory(_, name):
            return name
        }
    }

    public var title: String {
        switch location {
        case let .path(path):
            guard let listing else { return path }
            if listing.path == "/" { return "Files" }
            return (listing.path as NSString).lastPathComponent
        case let .source(_, name), let .directory(_, name):
            return name
        }
    }

    public var folders: [MediaItem] {
        (listing?.folders ?? []).sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public var videos: [MediaItem] {
        (listing?.items ?? [])
            .filter { $0.kind == .video }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public var audio: [MediaItem] {
        (listing?.items ?? [])
            .filter { $0.kind == .audio }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public var images: [MediaItem] {
        (listing?.imageItems ?? [])
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    public var isEmpty: Bool {
        !isLoading && folders.isEmpty && videos.isEmpty && audio.isEmpty && images.isEmpty
    }

    public var hasLoaded: Bool {
        listing != nil
    }

    public func load(force: Bool = false) async {
        guard force || listing == nil else { return }
        await fetch()
        await refreshHistory()
    }

    public func refresh() async {
        await fetch()
        await refreshHistory()
    }

    /// Reloads watch history without re-fetching the directory listing, so
    /// played indicators stay current while the browser is open.
    public func refreshHistory() async {
        do {
            let entries = try await client.watchHistory()
            historyEntries = entries.reduce(into: [:]) { result, entry in
                result[entry.mediaID] = entry
            }
            hasHistoryData = true
        } catch {
            // Leave the previous history in place when the server is
            // unreachable; indicators are simply not shown until it loads.
        }
    }

    public func historyEntry(for item: MediaItem) -> HistoryEntry? {
        historyEntries[item.id]
    }

    public func loadMore() async {
        guard let offset = nextOffset, !isLoading else { return }
        await fetch(offset: offset)
    }

    /// Re-browses this folder after a 404 from a stale opaque media ID and
    /// returns the current ID for the same name and kind.
    public func resolveFreshID(for item: MediaItem) async -> String? {
        await refresh()
        while true {
            if let match = listing?.items.first(where: {
                $0.name == item.name && $0.kind == item.kind
            }) {
                return match.id
            }
            guard nextOffset != nil else { return nil }
            await loadMore()
        }
    }

    func childLocation(for item: MediaItem) -> BrowseLocation {
        switch location {
        case let .path(path):
            if path == "/" {
                return .source(id: item.id, name: item.name)
            }
            return .path(item.path)
        case .source, .directory:
            return .directory(id: item.id, name: item.name)
        }
    }

    private func fetch(offset: Int? = nil) async {
        isLoading = true
        defer { isLoading = false }
        do {
            switch location {
            case let .path(path):
                if path == "/", offset == nil {
                    let sources = try await client.sources()
                    listing = BrowseListing(
                        path: "/",
                        items: sources.map {
                            MediaItem(id: $0.id, name: $0.name, path: "/\($0.id)", kind: .folder)
                        },
                        total: sources.count
                    )
                    nextOffset = nil
                } else {
                    let page = try await client.browse(path: path, offset: offset)
                    apply(page, replacing: offset == nil)
                }
            case let .source(id, _):
                let page = try await client.browseSource(sourceID: id, offset: offset)
                apply(page, replacing: offset == nil)
            case let .directory(id, _):
                let page = try await client.browseDirectory(directoryID: id, offset: offset)
                apply(page, replacing: offset == nil)
            }
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func apply(_ page: BrowseListing, replacing: Bool) {
        let existing = replacing ? [] : (listing?.items ?? [])
        var seen = Set(existing.map(\.id))
        var items = existing
        for item in page.items where seen.insert(item.id).inserted {
            items.append(item)
        }
        listing = BrowseListing(
            path: page.path,
            parentPath: page.parentPath,
            sourceID: page.sourceID,
            directoryID: page.directoryID,
            items: items,
            total: page.total,
            offset: page.offset,
            limit: page.limit,
            hasMore: page.hasMore
        )
        nextOffset = page.hasMore ? page.offset + page.items.count : nil
    }
}
#endif
