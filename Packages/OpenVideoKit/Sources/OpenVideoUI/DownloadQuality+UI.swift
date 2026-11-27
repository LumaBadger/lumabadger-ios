import OpenVideoCore

extension DownloadQuality: Identifiable {
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .original: "Original"
        case .high: "High (1080p)"
        case .medium: "Medium (720p)"
        case .low: "Low"
        }
    }
}
