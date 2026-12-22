import Darwin
import Foundation
import Network
import LumaBadgerCore

/// Resolves a Bonjour service announced by `BonjourDiscovery` into the
/// advertised host name plus its resolved LAN addresses.
@MainActor
public final class BonjourResolver: NSObject, @preconcurrency NetServiceDelegate {
    private var service: NetService?
    private var continuation: CheckedContinuation<BonjourResolution?, Never>?

    public override init() {
        super.init()
    }

    /// Resolves `serviceName` and returns the Bonjour host name and any IP
    /// addresses reported by the system. Returns nil on timeout or when the
    /// service cannot be resolved.
    public func resolve(
        serviceName: String,
        domain: String,
        scheme: String = "http"
    ) async -> BonjourResolution? {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            let service = NetService(
                domain: domain,
                type: BonjourDiscovery.serviceType + ".",
                name: serviceName
            )
            self.service = service
            service.delegate = self
            service.schedule(in: .main, forMode: .common)
            service.resolve(withTimeout: 5)
        }
    }

    public func netServiceDidResolveAddress(_ sender: NetService) {
        let hostName = sender.hostName.map {
            $0.hasSuffix(".") ? String($0.dropLast()) : $0
        }
        let addresses = (sender.addresses ?? [])
            .compactMap(Self.ipAddress(from:))
            .reduce(into: [String]()) { result, address in
                if !result.contains(address) {
                    result.append(address)
                }
            }

        guard hostName != nil || !addresses.isEmpty else {
            finish(with: nil)
            return
        }

        finish(
            with: BonjourResolution(
                serviceName: sender.name,
                hostName: hostName,
                port: sender.port,
                ipAddresses: addresses
            )
        )
    }

    public func netService(_ sender: NetService, didNotResolve errorDict: [String: NSNumber]) {
        finish(with: nil)
    }

    private func finish(with resolution: BonjourResolution?) {
        service?.stop()
        service = nil
        let continuation = self.continuation
        self.continuation = nil
        continuation?.resume(returning: resolution)
    }

    private nonisolated static func ipAddress(from data: Data) -> String? {
        data.withUnsafeBytes { rawBuffer -> String? in
            guard let baseAddress = rawBuffer.baseAddress else { return nil }
            let family = baseAddress.assumingMemoryBound(to: sockaddr.self).pointee.sa_family

            switch Int32(family) {
            case AF_INET:
                var address = baseAddress
                    .assumingMemoryBound(to: sockaddr_in.self)
                    .pointee
                    .sin_addr
                var buffer = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
                guard inet_ntop(AF_INET, &address, &buffer, socklen_t(INET_ADDRSTRLEN)) != nil else {
                    return nil
                }
                return string(from: buffer)

            case AF_INET6:
                var address = baseAddress
                    .assumingMemoryBound(to: sockaddr_in6.self)
                    .pointee
                    .sin6_addr
                var buffer = [CChar](repeating: 0, count: Int(INET6_ADDRSTRLEN))
                guard inet_ntop(AF_INET6, &address, &buffer, socklen_t(INET6_ADDRSTRLEN)) != nil else {
                    return nil
                }
                let value = string(from: buffer)
                return value.lowercased().hasPrefix("fe80:") ? nil : value

            default:
                return nil
            }
        }
    }

    private nonisolated static func string(from buffer: [CChar]) -> String {
        String(
            decoding: buffer.prefix { $0 != 0 }.map { UInt8(bitPattern: $0) },
            as: UTF8.self
        )
    }
}
