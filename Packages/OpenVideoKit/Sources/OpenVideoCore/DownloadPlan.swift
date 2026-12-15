/// The offline download strategy for a media item under the current server
/// capabilities and the user's conversion quality preference.
public struct OfflineDownloadPlan: Equatable, Sendable {
    public enum Action: Equatable, Sendable {
        case directDownload
        case convert
        case unavailable
    }

    public let action: Action
    public let quality: DownloadQuality

    public init(
        item: MediaItem,
        requestedQuality: DownloadQuality,
        supportsDownloadJobs: Bool,
        supportsQualityRenditions: Bool
    ) {
        let renditionRequired = supportsDownloadJobs
            && item.kind == .video
            && requestedQuality != .original
            && supportsQualityRenditions

        if renditionRequired {
            action = .convert
            quality = requestedQuality
        } else if item.supportsOfflinePlayback {
            action = .directDownload
            quality = .original
        } else if supportsDownloadJobs {
            action = .convert
            quality = .original
        } else {
            action = .unavailable
            quality = .original
        }
    }
}
