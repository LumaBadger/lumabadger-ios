import Foundation
import LumaBadgerCore

/// Merges the endpoints a server advertises into a saved server bookmark.
public enum AdvertisedEndpointMerger {
    /// Adds every usable advertised address to the bookmark. Addresses that
    /// cannot be used are skipped, duplicates keep a single entry, and the
    /// active address stays active. Advertisements from another server
    /// identity are ignored.
    public static func merged(
        into bookmark: ServerBookmark,
        advertised: ServerEndpointsResponse
    ) -> ServerBookmark {
        var updated = bookmark
        if let currentServerID = updated.serverID, advertised.serverID != currentServerID {
            return bookmark
        }
        if updated.serverID == nil {
            updated.serverID = advertised.serverID
        }

        let activeURL = updated.baseURL
        for endpoint in advertised.endpoints {
            guard let candidate = endpoint.model() else { continue }
            if candidate.kind == .external, candidate.url.scheme?.lowercased() != "https" {
                continue
            }
            updated.addEndpoint(
                url: candidate.url,
                kind: candidate.kind,
                label: candidate.label,
                addedByUser: false
            )
        }
        if let active = updated.endpoints.first(where: { $0.url == activeURL }) {
            _ = updated.setActiveEndpoint(id: active.id)
        } else {
            updated.setActiveAddress(activeURL, kind: .manual)
        }
        return updated
    }
}
