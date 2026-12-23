import Foundation
import LumaBadgerCore

/// Tracks completion order separately from the saved address ranking.
struct ConnectionPreference {
    private var preferred: Int?
    private var firstSuccess: Int?

    init(preferred: Int?) {
        self.preferred = preferred
    }

    static func index(
        in endpoints: [ServerEndpoint],
        context: ServerEndpointSelectionContext,
        explicit: UUID?
    ) -> Int? {
        if let explicit, let index = endpoints.firstIndex(where: { $0.id == explicit }) {
            return index
        }
        guard context.isLocalNetworkAvailable else { return nil }
        return endpoints.firstIndex { $0.kind == .bonjour || $0.kind == .lan }
    }

    mutating func succeeded(_ index: Int) -> Int? {
        if preferred == nil || index == preferred { return index }
        if firstSuccess == nil { firstSuccess = index }
        return nil
    }

    mutating func failed(_ index: Int) -> Int? {
        index == preferred ? expired() : nil
    }

    mutating func expired() -> Int? {
        preferred = nil
        return firstSuccess
    }
}
