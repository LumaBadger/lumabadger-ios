import Foundation
import Network
import LumaBadgerCore

/// Browses the local network for `_lumabadger._tcp` Bonjour services.
public final class BonjourDiscovery: @unchecked Sendable {
    public static let serviceType = "_lumabadger._tcp"

    private let lock = NSLock()
    private var browser: NWBrowser?
    private var continuation: AsyncStream<[DiscoveredServer]>.Continuation?
    private var servers: [String: DiscoveredServer] = [:]

    public init() {}

    /// Starts discovery and returns a stream of sorted server snapshots.
    /// The snapshot is re-emitted whenever a service appears or disappears.
    public func discover() -> AsyncStream<[DiscoveredServer]> {
        stop()
        return AsyncStream { continuation in
            self.lock.lock()
            self.continuation = continuation
            self.servers = [:]
            self.lock.unlock()

            continuation.onTermination = { [weak self] _ in
                self?.stop()
            }
            self.startBrowser()
        }
    }

    public func stop() {
        lock.lock()
        let browser = self.browser
        let continuation = self.continuation
        self.browser = nil
        self.continuation = nil
        self.servers = [:]
        lock.unlock()

        browser?.cancel()
        continuation?.finish()
    }

    private func startBrowser() {
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = true
        let browser = NWBrowser(
            for: .bonjour(type: Self.serviceType, domain: nil),
            using: parameters
        )

        browser.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            if case let .failed(error) = state {
                self.finish(with: error)
            }
        }

        browser.browseResultsChangedHandler = { [weak self] results, _ in
            self?.update(results: results)
        }

        lock.lock()
        self.browser = browser
        lock.unlock()
        browser.start(queue: DispatchQueue(label: "org.lumabadger.bonjour.browser"))
    }

    private func finish(with error: NWError) {
        lock.lock()
        let continuation = self.continuation
        self.continuation = nil
        let browser = self.browser
        self.browser = nil
        lock.unlock()
        browser?.cancel()
        continuation?.finish()
    }

    private func update(results: Set<NWBrowser.Result>) {
        var discovered: [DiscoveredServer] = []
        for result in results {
            let metadata = txtMetadata(from: result)
            switch result.endpoint {
            case let .service(name, _, domain, _):
                discovered.append(
                    DiscoveredServer(
                        serviceName: name,
                        domain: domain,
                        serverID: metadata.serverID,
                        version: metadata.version,
                        requiresPairing: metadata.requiresPairing
                    )
                )
            case let .hostPort(host, port):
                discovered.append(
                    DiscoveredServer(
                        serviceName: "\(host)",
                        domain: "\(port.rawValue)",
                        serverID: metadata.serverID,
                        version: metadata.version,
                        requiresPairing: metadata.requiresPairing
                    )
                )
            default:
                continue
            }
        }

        lock.lock()
        var current: [String: DiscoveredServer] = [:]
        for server in discovered {
            current[server.id] = server
        }
        servers = current
        let snapshot = servers.values.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
        let continuation = self.continuation
        lock.unlock()

        continuation?.yield(snapshot)
    }

    private func txtMetadata(
        from result: NWBrowser.Result
    ) -> BonjourTXTRecord {
        guard case let .bonjour(txt) = result.metadata else {
            return BonjourTXTRecord()
        }
        var entries: [String: String] = [:]
        for key in BonjourTXTRecord.supportedKeys {
            guard let entry = txt.getEntry(for: key) else { continue }
            switch entry {
            case let .string(string):
                entries[key] = string
            case let .data(data):
                entries[key] = String(data: data, encoding: .utf8)
            case .empty:
                entries[key] = ""
            case .none:
                continue
            @unknown default:
                continue
            }
        }
        return BonjourTXTRecord(entries: entries)
    }
}
