import Foundation
import Observation
#if canImport(UIKit)
import UIKit
#endif
import OpenVideoCore
import OpenVideoNetwork
import OpenVideoStorage

public enum ConnectionState: Equatable, Sendable {
    case disconnected
    case connecting(URL)
    case connected(ServerBookmark)
    case failed(String)
}

public enum AppEnvironmentError: LocalizedError, Sendable {
    case unableToResolve(String)
    case invalidAddress
    case serverIdentityMismatch
    case noReachableEndpoint

    public var errorDescription: String? {
        switch self {
        case let .unableToResolve(name):
            return "Could not resolve \(name) on the local network."
        case .invalidAddress:
            return "Enter a valid host name or IP address."
        case .serverIdentityMismatch:
            return "That address belongs to a different OpenVideo server."
        case .noReachableEndpoint:
            return "Could not reach this server at any saved address."
        }
    }
}

public struct PairingTarget: Identifiable, Sendable {
    public let id = UUID()
    public let name: String
    public let baseURL: URL
    public let endpoints: [ServerEndpoint]
    public let existingBookmark: ServerBookmark?

    public init(
        name: String,
        baseURL: URL,
        endpoints: [ServerEndpoint] = [],
        existingBookmark: ServerBookmark? = nil
    ) {
        self.name = name
        self.baseURL = baseURL

        var resolved = endpoints
        if !resolved.contains(where: { $0.url == baseURL }) {
            resolved.insert(ServerEndpoint(url: baseURL, kind: .manual), at: 0)
        }
        self.endpoints = resolved
        self.existingBookmark = existingBookmark
    }
}

/// The app-wide connection coordinator: owns saved bookmarks, Bonjour
/// discovery, the active API client, and pairing.
@MainActor
@Observable
public final class AppEnvironment {
    public private(set) var bookmarks: [ServerBookmark] = []
    public private(set) var discoveredServers: [DiscoveredServer] = []
    public private(set) var connectionState: ConnectionState = .disconnected
    public private(set) var activeServer: ServerBookmark?
    public private(set) var serverInfo: ServerInfo?
    public private(set) var client: OpenVideoAPIClient?
    public private(set) var downloads: DownloadManager?
    public private(set) var isDiscovering = false
    public private(set) var needsRePairing = false
    public private(set) var historyRevision = 0
    public var banner: String?

    private let repository: BookmarkRepository?
    private let deviceNameOverride: String?
    private let tokenStore: any TokenStore
    private let discovery: BonjourDiscovery
    private let resolver = BonjourResolver()
    private var discoveryTask: Task<Void, Never>?

    public init(
        database: AppDatabase? = try? AppDatabase.makeDefault(),
        tokenStore: any TokenStore = KeychainTokenStore(),
        discovery: BonjourDiscovery = BonjourDiscovery(),
        deviceName: String? = nil
    ) {
        self.repository = database.map(BookmarkRepository.init(database:))
        if let database {
            self.downloads = DownloadManager(database: database)
        } else {
            self.downloads = nil
        }
        self.tokenStore = tokenStore
        self.discovery = discovery
        self.deviceNameOverride = deviceName
    }

    public static var defaultDeviceName: String {
        #if canImport(UIKit)
        let name = UIDevice.current.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = UIDevice.current.localizedModel
        if !name.isEmpty, name != UIDevice.current.model, name != model {
            return name
        }
        return model.isEmpty ? "OpenVideo" : model
        #else
        return "OpenVideo for Mac"
        #endif
    }

    public static let deviceNamePreferenceKey = "openvideo.deviceName"

    /// The name this device reports to servers when pairing. Uses the stored
    /// custom name when present, otherwise the system device name.
    public var deviceName: String {
        if let deviceNameOverride { return deviceNameOverride }
        if let stored = UserDefaults.standard
            .string(forKey: Self.deviceNamePreferenceKey)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
           !stored.isEmpty {
            return stored
        }
        return Self.defaultDeviceName
    }

    public var isConnected: Bool {
        if case .connected = connectionState { return true }
        return false
    }

    public var savedBookmarks: [ServerBookmark] { bookmarks }

    public func supports(_ capability: ServerCapability) -> Bool {
        serverInfo?.supports(capability) ?? false
    }

    /// Whether the connected server can convert incompatible media for
    /// offline playback.
    public var supportsDownloadJobs: Bool {
        serverInfo?.supportsDownloadJobs ?? false
    }

    /// Increments when server-side watch history changes outside the History
    /// tab, so that tab can reload when the user returns to it.
    public func notifyHistoryChanged() {
        historyRevision += 1
    }

    public func bootstrap() async {
        reloadBookmarks()
        startDiscovery()
        let recent = bookmarks
            .filter { $0.lastUsedAt != nil }
            .max { ($0.lastUsedAt ?? .distantPast) < ($1.lastUsedAt ?? .distantPast) }
        if let recent, activeServer == nil {
            await connect(to: recent, silently: true)
        }
    }

    // MARK: - Bookmark persistence

    public func reloadBookmarks() {
        guard let repository else { return }
        do {
            let all = try repository.all().sorted {
                ($0.lastUsedAt ?? .distantPast) > ($1.lastUsedAt ?? .distantPast)
            }
            var seenServerIDs = Set<String>()
            var kept: [ServerBookmark] = []
            var duplicateIDs: [UUID] = []
            for bookmark in all {
                if let serverID = bookmark.serverID {
                    guard seenServerIDs.insert(serverID).inserted else {
                        duplicateIDs.append(bookmark.id)
                        continue
                    }
                }
                kept.append(bookmark)
            }
            for id in duplicateIDs {
                try? repository.delete(id: id)
                try? tokenStore.removeToken(for: id)
            }
            bookmarks = kept.sorted {
                $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending
            }
        } catch {
            banner = "Could not load saved servers: \(error.localizedDescription)"
        }
    }

    public func forget(_ bookmark: ServerBookmark) {
        do {
            try repository?.delete(id: bookmark.id)
            try tokenStore.removeToken(for: bookmark.id)
            if activeServer?.id == bookmark.id {
                disconnect()
            }
            reloadBookmarks()
        } catch {
            banner = "Could not remove server: \(error.localizedDescription)"
        }
    }

    // MARK: - Discovery

    public func startDiscovery() {
        guard discoveryTask == nil else { return }
        isDiscovering = true
        let stream = discovery.discover()
        discoveryTask = Task { [weak self] in
            for await servers in stream {
                guard let self else { return }
                self.discoveredServers = servers
            }
            self?.isDiscovering = false
        }
    }

    public func stopDiscovery() {
        discoveryTask?.cancel()
        discoveryTask = nil
        discovery.stop()
        isDiscovering = false
    }

    public func resolve(_ server: DiscoveredServer) async -> BonjourResolution? {
        await resolver.resolve(serviceName: server.serviceName, domain: server.domain)
    }

    // MARK: - Connection

    public func connect(to bookmark: ServerBookmark, silently: Bool = false) async {
        var bookmark = bookmark
        connectionState = .connecting(bookmark.baseURL)

        let token = try? tokenStore.token(for: bookmark.id)
        let ordered = ServerEndpointSelection.ordered(
            bookmark.endpoints,
            context: selectionContext(for: bookmark)
        )

        var lastError: Error?
        var sawIdentityMismatch = false
        var sawUnauthorized = false

        for endpoint in ordered {
            connectionState = .connecting(endpoint.url)
            do {
                let probe = makeProbeClient(baseURL: endpoint.url)
                let info = try await probe.serverInfo()

                if let expectedID = bookmark.serverID,
                   let actualID = info.id,
                   expectedID != actualID {
                    sawIdentityMismatch = true
                    bookmark.recordEndpointResult(id: endpoint.id, succeeded: false)
                    continue
                }

                let client = makeClient(
                    configuration: APIConfiguration(baseURL: endpoint.url, token: token)
                )
                if token != nil {
                    do {
                        _ = try await client.sources()
                    } catch let error as APIError where error.isUnauthorized {
                        throw error
                    } catch {
                        // Some servers expose playback without source browsing.
                    }
                }

                _ = bookmark.setActiveEndpoint(id: endpoint.id)
                bookmark.recordEndpointResult(id: endpoint.id, succeeded: true)
                bookmark.serverID = info.id ?? bookmark.serverID
                bookmark.lastUsedAt = Date()

                self.client = client
                downloads?.updateClient(client)
                self.serverInfo = info
                bookmark = await mergingAdvertisedEndpoints(into: bookmark, using: client)

                try? repository?.save(bookmark)
                try? repository?.markUsed(id: bookmark.id)
                reloadBookmarks()
                activeServer = bookmark
                needsRePairing = false
                connectionState = .connected(bookmark)
                banner = nil
                return
            } catch {
                bookmark.recordEndpointResult(
                    id: endpoint.id,
                    succeeded: false
                )
                lastError = error
                if let apiError = error as? APIError, apiError.isUnauthorized {
                    sawUnauthorized = true
                    if bookmark.serverID != nil {
                        break
                    }
                }
            }
        }

        try? repository?.save(bookmark)
        reloadBookmarks()
        client = nil
        downloads?.updateClient(nil)
        serverInfo = nil

        if sawUnauthorized {
            activeServer = bookmark
            needsRePairing = true
            let message = "This server no longer accepts the saved pairing. Re-pair to continue."
            connectionState = .failed(message)
            if !silently {
                banner = message
            }
            return
        }

        activeServer = nil
        needsRePairing = false
        let message: String
        if sawIdentityMismatch {
            message = AppEnvironmentError.serverIdentityMismatch.errorDescription ?? "Server identity mismatch."
        } else {
            message = lastError?.localizedDescription
                ?? AppEnvironmentError.noReachableEndpoint.errorDescription
                ?? "Could not reach this server."
        }
        connectionState = .failed(message)
        if !silently {
            banner = message
        }
    }

    public func connect(to address: URL) async {
        let bookmark = ServerBookmark(name: address.host ?? address.absoluteString, baseURL: address)
        await connect(to: bookmark, silently: true)
    }

    public func disconnect() {
        client = nil
        downloads?.updateClient(nil)
        serverInfo = nil
        activeServer = nil
        needsRePairing = false
        connectionState = .disconnected
    }

    private func makeClient(configuration: APIConfiguration) -> OpenVideoAPIClient {
        OpenVideoAPIClient(
            configuration: configuration,
            onUnauthorized: { [weak self] in
                Task { @MainActor in
                    self?.handleUnauthorized()
                }
            }
        )
    }

    private func makeProbeClient(baseURL: URL) -> OpenVideoAPIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 4
        configuration.timeoutIntervalForResource = 6
        return OpenVideoAPIClient(
            configuration: APIConfiguration(baseURL: baseURL),
            session: URLSession(configuration: configuration)
        )
    }

    private func selectionContext(for bookmark: ServerBookmark) -> ServerEndpointSelectionContext {
        let kind = bookmark.activeEndpoint?.kind
        return kind == .external ? .remoteNetwork : .localNetwork
    }

    private func handleUnauthorized() {
        guard isConnected else { return }
        client = nil
        downloads?.updateClient(nil)
        serverInfo = nil
        needsRePairing = true
        let message = "This server no longer accepts the saved pairing. Re-pair to continue."
        connectionState = .failed(message)
        banner = message
    }

    // MARK: - Pairing

    /// Persists a custom device name chosen during pairing so later pairings
    /// default to it, and returns the name to report to the server.
    private func resolvedDeviceName(_ candidate: String?) -> String {
        guard let candidate else { return deviceName }
        let trimmed = candidate.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return deviceName }
        UserDefaults.standard.set(trimmed, forKey: Self.deviceNamePreferenceKey)
        return trimmed
    }

    /// Pairs a new address with its 6-digit PIN, stores the token in the
    /// Keychain and persists a bookmark with every discovered endpoint
    /// candidate.
    public func pairAndSave(
        name: String,
        baseURL: URL,
        endpoints: [ServerEndpoint] = [],
        pin: String,
        deviceName: String? = nil
    ) async throws {
        let deviceName = resolvedDeviceName(deviceName)
        let pairingClient = OpenVideoAPIClient(configuration: APIConfiguration(baseURL: baseURL))
        let response = try await pairingClient.pair(pin: pin, deviceName: deviceName)

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmedName.isEmpty ? (response.serverName ?? baseURL.host ?? "OpenVideo") : trimmedName

        var candidates = endpoints
        if !candidates.contains(where: { $0.url == baseURL }) {
            candidates.insert(ServerEndpoint(url: baseURL, kind: .manual), at: 0)
        }

        let identityMatch = response.serverID.flatMap { serverID in
            bookmarks.first { $0.serverID == serverID }
        }
        var bookmark = identityMatch
            ?? bookmarks.first { $0.baseURL == baseURL }
            ?? ServerBookmark(name: resolvedName, baseURL: baseURL, endpoints: candidates)
        bookmark.name = resolvedName
        for candidate in candidates {
            bookmark.addEndpoint(
                url: candidate.url,
                kind: candidate.kind,
                label: candidate.label,
                addedByUser: candidate.addedByUser
            )
        }
        if let active = bookmark.endpoints.first(where: { $0.url == baseURL }) {
            _ = bookmark.setActiveEndpoint(id: active.id)
        } else {
            bookmark.setActiveAddress(baseURL, kind: .manual)
        }
        bookmark.serverID = response.serverID ?? bookmark.serverID
        bookmark.deviceID = response.deviceID ?? bookmark.deviceID
        bookmark.lastUsedAt = Date()

        try tokenStore.saveToken(response.clientToken, for: bookmark.id)

        let client = makeClient(
            configuration: APIConfiguration(baseURL: baseURL, token: response.clientToken)
        )
        self.client = client
        downloads?.updateClient(client)
        serverInfo = try? await client.serverInfo()
        bookmark = await mergingAdvertisedEndpoints(into: bookmark, using: client)

        try repository?.save(bookmark)
        reloadBookmarks()
        activeServer = bookmark
        needsRePairing = false
        connectionState = .connected(bookmark)
        banner = nil
    }

    /// Re-pairs an existing bookmark (for example after the server rotated
    /// its client tokens).
    public func pairExisting(
        _ bookmark: ServerBookmark,
        pin: String,
        deviceName: String? = nil
    ) async throws {
        let deviceName = resolvedDeviceName(deviceName)
        let pairingClient = OpenVideoAPIClient(configuration: APIConfiguration(baseURL: bookmark.baseURL))
        let response = try await pairingClient.pair(pin: pin, deviceName: deviceName)
        var updated = bookmark
        updated.serverID = response.serverID ?? bookmark.serverID
        updated.deviceID = response.deviceID ?? bookmark.deviceID
        updated.lastUsedAt = Date()
        try tokenStore.saveToken(response.clientToken, for: updated.id)

        let client = makeClient(
            configuration: APIConfiguration(baseURL: updated.baseURL, token: response.clientToken)
        )
        self.client = client
        downloads?.updateClient(client)
        serverInfo = try? await client.serverInfo()
        updated = await mergingAdvertisedEndpoints(into: updated, using: client)

        try repository?.save(updated)
        reloadBookmarks()
        activeServer = updated
        needsRePairing = false
        connectionState = .connected(updated)
        banner = nil
    }

    /// Adds endpoint candidates advertised by the server when it supports the
    /// endpoint API. The base URL used for pairing stays active, and endpoints
    /// from a different server identity are ignored.
    private func mergingAdvertisedEndpoints(
        into bookmark: ServerBookmark,
        using client: OpenVideoAPIClient
    ) async -> ServerBookmark {
        guard let response = try? await client.serverEndpoints() else {
            return bookmark
        }

        var updated = bookmark
        if let advertisedServerID = response.serverID, let currentServerID = updated.serverID,
           advertisedServerID != currentServerID {
            return bookmark
        }
        if updated.serverID == nil, let advertisedServerID = response.serverID {
            updated.serverID = advertisedServerID
        }

        let activeURL = updated.baseURL
        for advertised in response.endpoints {
            let candidate = advertised.model()
            if candidate.kind == .external, candidate.url.scheme?.lowercased() != "https" {
                continue
            }
            updated.addEndpoint(
                url: candidate.url,
                kind: candidate.kind,
                label: candidate.label,
                addedByUser: false
            )
        }
        if let active = updated.endpoints.first(where: { $0.url == activeURL }) {
            _ = updated.setActiveEndpoint(id: active.id)
        } else {
            updated.setActiveAddress(activeURL, kind: .manual)
        }
        return updated
    }
}
