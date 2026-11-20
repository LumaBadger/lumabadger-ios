import Foundation
import Network
import OpenVideoCore

/// Resolves a Bonjour service announced by `BonjourDiscovery` into a base URL.
@MainActor
public final class BonjourResolver: NSObject, @preconcurrency NetServiceDelegate {
    private var service: NetService?
    private var continuation: CheckedContinuation<URL?, Never>?

    public override init() {
        super.init()
    }

    /// Resolves `serviceName` to `http://host:port`. Returns nil on timeout
    /// or when the service cannot be resolved.
    public func resolve(serviceName: String, domain: String, scheme: String = "http") async -> URL? {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            let service = NetService(
                domain: domain,
                type: "_openvideo._tcp.",
                name: serviceName
            )
            self.service = service
            service.delegate = self
            service.schedule(in: .main, forMode: .common)
            service.resolve(withTimeout: 5)
        }
    }

    public func netServiceDidResolveAddress(_ sender: NetService) {
        guard let hostName = sender.hostName else {
            finish(with: nil)
            return
        }
        let host = hostName.hasSuffix(".") ? String(hostName.dropLast()) : hostName
        finish(with: URL(string: "http://\(host):\(sender.port)"))
    }

    public func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        finish(with: nil)
    }

    private func finish(with url: URL?) {
        service?.stop()
        service = nil
        let continuation = self.continuation
        self.continuation = nil
        continuation?.resume(returning: url)
    }
}
