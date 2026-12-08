import OpenVideoCore

extension DownloadQuality: Identifiable {
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .original: "Original"
        case .high: "1080p"
        case .medium: "720p"
        case .low: "480p"
        }
    }
}
