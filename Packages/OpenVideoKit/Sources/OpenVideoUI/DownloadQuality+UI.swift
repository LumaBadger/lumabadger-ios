import OpenVideoCore

extension DownloadQuality: Identifiable {
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .original: "Original"
        case .p1080: "1080p"
        case .p720: "720p"
        case .p480: "480p"
        }
    }
}
