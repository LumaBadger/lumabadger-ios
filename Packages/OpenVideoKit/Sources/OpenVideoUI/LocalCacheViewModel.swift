#if canImport(UIKit)
import Foundation
import Observation

/// Reports and clears the disposable media caches kept on this device.
@MainActor
@Observable
final class LocalCacheViewModel {
    private(set) var thumbnailBytes: Int64 = 0
    private(set) var networkBytes: Int64 = 0
    private(set) var isClearing = false

    var totalBytes: Int64 { thumbnailBytes + networkBytes }

    func refresh() async {
        thumbnailBytes = await ThumbnailCache.shared.totalBytes()
        let cache = URLCache.shared
        networkBytes = Int64(cache.currentDiskUsage + cache.currentMemoryUsage)
    }

    func clear() async {
        guard !isClearing else { return }
        isClearing = true
        URLCache.shared.removeAllCachedResponses()
        await ThumbnailCache.shared.removeAll()
        isClearing = false
        await refresh()
    }
}
#endif
