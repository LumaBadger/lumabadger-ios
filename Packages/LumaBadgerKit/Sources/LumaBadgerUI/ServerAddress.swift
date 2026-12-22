import Foundation
import LumaBadgerCore

public enum StreamingQuality: String, CaseIterable, Identifiable, Sendable {
    case original
    case p1080
    case p720
    case p480

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .original: return "Original"
        case .p1080: return "1080p"
        case .p720: return "720p"
        case .p480: return "480p"
        }
    }

    public var serverValue: String? {
        switch self {
        case .original: return nil
        case .p1080: return "1080p"
        case .p720: return "720p"
        case .p480: return "480p"
        }
    }
}

public enum ServerAddress {
    /// Builds a base URL from the manual-entry fields. Accepts raw hosts,
    /// MagicDNS names, IP addresses, and full URLs pasted by the user.
    public static func makeURL(host: String, port: Int?, secure: Bool) -> URL? {
        var value = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else { return nil }
        let fullURL = value.contains("://")
        if !fullURL {
            value = (secure ? "https://" : "http://") + value
        }
        guard var components = URLComponents(string: value),
              let scheme = components.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = components.host, !host.isEmpty,
              components.user == nil, components.password == nil else {
            return nil
        }
        if !fullURL, components.port == nil, let port, (1...65535).contains(port) {
            components.port = port
        }
        components.query = nil
        components.fragment = nil
        while components.percentEncodedPath.hasSuffix("/") { components.percentEncodedPath.removeLast() }
        return components.url
    }
}
