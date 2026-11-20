#if canImport(UIKit)
import Foundation
import Observation
import OpenVideoCore
import OpenVideoNetwork

/// Loads one directory listing from the server and exposes it to SwiftUI.
@MainActor
@Observable
public final class BrowseViewModel {
    public let path: String
    public private(set) var listing: DirectoryListing?
    public private(set) var isLoading = false
    public var errorMessage: String?

    private let client: OpenVideoAPIClient

    public init(client: OpenVideoAPIClient, path: String) {
        self.client = client
        self.path = path
    }

    public var title: String {
        guard let listing else { return path }
        if listing.path == "/" { return "Files" }
        return (listing.path as NSString).lastPathComponent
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

    public var isEmpty: Bool {
        !isLoading && folders.isEmpty && videos.isEmpty && audio.isEmpty
    }

    public func load(force: Bool = false) async {
        guard force || listing == nil else { return }
        await fetch()
    }

    public func refresh() async {
        await fetch()
    }

    private func fetch() async {
        isLoading = true
        defer { isLoading = false }
        do {
            listing = try await client.browse(path: path)
            errorMessage = nil
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
#endif
