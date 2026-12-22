import Foundation
import LumaBadgerCore

/// The addresses returned for one Bonjour service lookup.
///
/// The Bonjour host name is kept separately from the resolved IP addresses so
/// the client can prefer the stable name when it is reachable while still
/// retaining LAN addresses for VPN and network-change fallback.
public struct BonjourResolution: Hashable, Sendable {
    public var serviceName: String
    public var hostName: String?
    public var port: Int
    public var ipAddresses: [String]
    public var scheme: String

    public init(
        serviceName: String,
        hostName: String?,
        port: Int,
        ipAddresses: [String],
        scheme: String = "http"
    ) {
        self.serviceName = serviceName
        self.hostName = hostName
        self.port = port
        self.ipAddresses = ipAddresses
        self.scheme = scheme
    }

    public var hostnameURL: URL? {
        hostName.flatMap(makeURL(host:))
    }

    public var addressURLs: [URL] {
        let ordered = ipAddresses.filter { !$0.contains(":") }
            + ipAddresses.filter { $0.contains(":") }
        return ordered.compactMap(makeURL(host:))
    }

    /// The Bonjour host first, followed by resolved LAN addresses.
    public var urls: [URL] {
        ([hostnameURL].compactMap { $0 } + addressURLs).reduce(into: []) { result, url in
            if !result.contains(url) {
                result.append(url)
            }
        }
    }

    /// Converts the resolution into bookmark endpoint candidates.
    public func endpointCandidates() -> [ServerEndpoint] {
        var candidates: [ServerEndpoint] = []
        if let hostnameURL {
            candidates.append(
                ServerEndpoint(url: hostnameURL, kind: .bonjour, label: hostName)
            )
        }
        for url in addressURLs {
            candidates.append(ServerEndpoint(url: url, kind: .lan))
        }
        return candidates
    }

    private func makeURL(host: String) -> URL? {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.port = port
        return components.url
    }
}
