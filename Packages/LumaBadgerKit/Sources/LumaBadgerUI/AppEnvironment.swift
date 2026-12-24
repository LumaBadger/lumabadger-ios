import Foundation
import Network
import Observation
#if canImport(UIKit)
import UIKit
#endif
import LumaBadgerCore
import LumaBadgerNetwork
import LumaBadgerStorage

public enum ConnectionState: Equatable, Sendable {
    case disconnected
    case connecting(URL)
    case connected(ServerBookmark)
    case failed(String)
    case unsupportedServer(String)
}

private enum ConnectionAttemptResult {
    case success(bookmark: ServerBookmark, client: LumaBadgerAPIClient, info: ServerInfo)
    case identityMismatch
    case unauthorized(Error)
    case unsupportedServer(Error)
    case failure(Error)
}

private struct NetworkPathContext: Sendable {
    var isSatisfied = true
    var isLocal = true
    var isExpensive = false
    var isConstrained = false

    var signature: String {
        "\(isSatisfied)-\(isLocal)-\(isExpensive)-\(isConstrained)"
    }
}

private struct ConnectionRaceOutcome {
    let result: ConnectionAttemptResult
    let failedEndpoints: [ServerEndpoint]

    var success: (bookmark: ServerBookmark, client: LumaBadgerAPIClient, info: ServerInfo)? {
        guard case let .success(bookmark, client, info) = result else { return nil }
        return (bookmark, client, info)
    }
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
            return "That address belongs to a different LumaBadger server."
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
    public let bonjourServiceName: String?
    public let bonjourDomain: String?
    public let existingBookmark: ServerBookmark?

    public init(
        name: String,
        baseURL: URL,
        endpoints: [ServerEndpoint] = [],
        bonjourServiceName: String? = nil,
        bonjourDomain: String? = nil,
        existingBookmark: ServerBookmark? = nil
    ) {
        self.name = name
        self.baseURL = baseURL

        var resolved = endpoints
        if !resolved.contains(where: { $0.url == baseURL }) {
            resolved.insert(ServerEndpoint(url: baseURL, kind: .manual), at: 0)
        }
        self.endpoints = resolved
        self.bonjourServiceName = bonjourServiceName ?? existingBookmark?.bonjourServiceName
        self.bonjourDomain = bonjourDomain ?? existingBookmark?.bonjourDomain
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
    public private(set) var client: LumaBadgerAPIClient?
    public private(set) var downloads: DownloadManager?
    public private(set) var isDiscovering = false
    public private(set) var needsRePairing = false
    public private(set) var unsupportedServerBookmark: ServerBookmark?
    public private(set) var historyRevision = 0
    public var banner: String?

    private let repository: BookmarkRepository?
    private let deviceNameOverride: String?
    private let tokenStore: any TokenStore
    /// Creates the sessions used to probe servers. Tests replace it to stub
    /// network traffic.
    internal var sessionProvider: (URLSessionConfiguration) -> URLSession = { configuration in
        URLSession(configuration: configuration)
    }
    private let discovery: BonjourDiscovery
    private let resolver = BonjourResolver()
    private var discoveryTask: Task<Void, Never>?
    private let pathMonitor = NWPathMonitor()
    private var hasStartedPathMonitor = false
    private var networkContext = NetworkPathContext()
    private var lastNetworkPathSignature: String?
    private var connectionTask: Task<Void, Never>?
    private var connectionTaskID: UUID?
    private var connectionGeneration = 0

    /// A new connection, including a reconnect to the same server, starts a
    /// fresh SwiftUI task for optional address discovery.
    public var connectedGeneration: Int? { isConnected ? connectionGeneration : nil }

    var endpointLookup: (LumaBadgerAPIClient) async -> AdvertisedEndpointLookup.Outcome = {
        await AdvertisedEndpointLookup.lookup(using: $0)
    }

    /// Replaces the default 512 KB memory / 10 MB disk cache with limits
    /// suitable for browsing a media library.
    private static let sharedURLCacheConfigured: Void = {
        URLCache.shared = URLCache(
            memoryCapacity: 32 * 1024 * 1024,
            diskCapacity: 256 * 1024 * 1024,
            directory: nil
        )
    }()

    public init(
        database: AppDatabase? = try? AppDatabase.makeDefault(),
        tokenStore: any TokenStore = KeychainTokenStore(),
        discovery: BonjourDiscovery = BonjourDiscovery(),
        deviceName: String? = nil
    ) {
        _ = Self.sharedURLCacheConfigured
        DownloadQuality.migrateLegacyDefaults()
        self.repository = database.map(BookmarkRepository.init(database:))
        self.tokenStore = tokenStore
        self.discovery = discovery
        self.deviceNameOverride = deviceName
        if let database {
            let manager = DownloadManager(database: database)
            manager.onConversionReadinessLost = { [weak self] in
                Task { await self?.refreshServerInfo() }
            }
            self.downloads = manager
        } else {
            self.downloads = nil
        }
    }

    public static var defaultDeviceName: String {
        #if canImport(UIKit)
        let name = UIDevice.current.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let model = UIDevice.current.localizedModel
        if !name.isEmpty, name != UIDevice.current.model, name != model {
            return name
        }
        return model.isEmpty ? "LumaBadger" : model
        #else
        return "LumaBadger for Mac"
        #endif
    }

    public static let deviceNamePreferenceKey = "lumabadger.deviceName"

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

    /// Whether non-Original streaming qualities can use the v6 explicit
    /// rendition values. Older servers stream the original file.
    public var supportsExplicitStreamingQuality: Bool {
        serverInfo?.supportsExplicitStreamingQuality ?? false
    }

    /// Whether the server can produce explicit download renditions in addition
    /// to its existing conversion jobs.
    public var supportsDownloadQualityRenditions: Bool {
        serverInfo?.supportsDownloadQualityRenditions ?? false
    }

    /// Increments when server-side watch history changes outside the History
    /// tab, so that tab can reload when the user returns to it.
    public func notifyHistoryChanged() {
        historyRevision += 1
    }

    public func bootstrap() async {
        reloadBookmarks()
        startDiscovery()
        startNetworkMonitoring()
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

    // MARK: - Connection addresses

    /// Adds a user-supplied address to a saved server without re-pairing.
    public func addConnectionAddress(
        to bookmarkID: UUID,
        url: URL,
        label: String?
    ) async -> Bool {
        await mutateConnectionAddresses(for: bookmarkID) { bookmark in
            guard !bookmark.endpoints.contains(where: { $0.url == url }) else {
                return false
            }
            bookmark.addEndpoint(
                url: url,
                kind: .manual,
                label: label,
                addedByUser: true
            )
            return true
        }
    }

    /// Changes a saved address without re-pairing. The server identity is
    /// checked before the saved token is sent to the new address.
    public func updateConnectionAddress(
        _ endpointID: UUID,
        in bookmarkID: UUID,
        url: URL,
        label: String?
    ) async -> Bool {
        await mutateConnectionAddresses(for: bookmarkID) { bookmark in
            bookmark.updateEndpoint(id: endpointID, url: url, label: label)
        }
    }

    public func selectConnectionAddress(
        _ endpointID: UUID,
        for bookmarkID: UUID
    ) async -> Bool {
        await mutateConnectionAddresses(
            for: bookmarkID,
            preferredEndpointID: endpointID
        ) { bookmark in
            bookmark.setActiveEndpoint(id: endpointID)
        }
    }

    public func removeConnectionAddress(
        _ endpointID: UUID,
        from bookmarkID: UUID
    ) async -> Bool {
        await mutateConnectionAddresses(for: bookmarkID) { bookmark in
            bookmark.removeEndpoint(id: endpointID)
        }
    }

    private func mutateConnectionAddresses(
        for bookmarkID: UUID,
        preferredEndpointID: UUID? = nil,
        _ mutate: (inout ServerBookmark) -> Bool
    ) async -> Bool {
        guard let repository,
              var saved = bookmarks.first(where: { $0.id == bookmarkID }) else {
            return false
        }

        let previousURL = saved.baseURL
        guard mutate(&saved) else { return false }

        do {
            try repository.save(saved)
        } catch {
            banner = "Could not save addresses: \(error.localizedDescription)"
            return false
        }

        reloadBookmarks()
        guard activeServer?.id == bookmarkID else { return true }
        activeServer = saved

        if isConnected {
            if previousURL != saved.baseURL {
                await connect(
                    to: saved,
                    silently: true,
                    preferredEndpointID: preferredEndpointID
                )
            } else {
                connectionState = .connected(saved)
            }
        }
        return true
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

    public func resolve(_ server: DiscoveredServer) async -> BonjourResolution? {
        await resolver.resolve(serviceName: server.serviceName, domain: server.domain)
    }

    // MARK: - Connection

    public func connect(
        to bookmark: ServerBookmark,
        silently: Bool = false,
        preferredEndpointID: UUID? = nil
    ) async {
        if let connectionTask, connectionTaskID == bookmark.id {
            if preferredEndpointID == nil {
                await connectionTask.value
                return
            }
            connectionTask.cancel()
        }

        connectionTask?.cancel()
        connectionGeneration += 1
        let generation = connectionGeneration
        connectionTaskID = bookmark.id
        let task = Task { @MainActor [weak self] in
            guard let self else { return }
            await self.performConnect(
                to: bookmark,
                silently: silently,
                generation: generation,
                preferredEndpointID: preferredEndpointID
            )
        }
        connectionTask = task
        await task.value
        if connectionGeneration == generation {
            connectionTask = nil
            connectionTaskID = nil
        }
    }

    private func performConnect(
        to bookmark: ServerBookmark,
        silently: Bool,
        generation: Int,
        preferredEndpointID: UUID?
    ) async {
        var bookmark = bookmark
        guard generation == connectionGeneration, !Task.isCancelled else { return }
        connectionState = .connecting(bookmark.baseURL)

        let token = try? tokenStore.token(for: bookmark.id)
        var attemptedURLs = Set<URL>()
        var refreshedBonjourCandidates = false
        var lastError: Error?
        var sawIdentityMismatch = false
        var sawUnauthorized = false
        var sawUnsupportedServer = false

        if bookmark.serverID == nil, token != nil,
           let manual = bookmark.endpoints.first(where: { $0.kind == .manual }) {
            if let info = try? await makeProbeClient(baseURL: manual.url).serverInfo() {
                guard generation == connectionGeneration, !Task.isCancelled else { return }
                bookmark.serverID = info.serverID
                try? repository?.save(bookmark)
                reloadBookmarks()
            }
        }

        connectionLoop: while true {
            guard generation == connectionGeneration, !Task.isCancelled else { return }
            let ordered = ServerEndpointSelection.ordered(
                bookmark.endpoints,
                context: selectionContext(for: bookmark),
                preferring: preferredEndpointID
            )
            let identityUnknown = bookmark.serverID == nil && token != nil
            let pending = ordered.filter {
                !attemptedURLs.contains($0.url) && (!identityUnknown || $0.kind == .manual)
            }

            if !pending.isEmpty {
                for endpoint in pending {
                    attemptedURLs.insert(endpoint.url)
                }
                connectionState = .connecting(pending[0].url)

                let race = await raceConnections(
                    to: pending, on: bookmark, token: token,
                    preferredEndpointID: preferredEndpointID
                )
                // Apply every completed failure to the winning snapshot before saving.
                if let success = race.success { bookmark = success.bookmark }
                for endpoint in race.failedEndpoints {
                    bookmark.recordEndpointResult(id: endpoint.id, succeeded: false)
                }

                guard generation == connectionGeneration, !Task.isCancelled else { return }

                switch race.result {
                case .success:
                    guard let success = race.success else { break connectionLoop }
                    if bookmark.bonjourServiceName == nil,
                       let discovered = discoveredServers.first(where: { $0.serverID == success.info.serverID }) {
                        bookmark.bonjourServiceName = discovered.serviceName
                        bookmark.bonjourDomain = discovered.domain
                    }

                    self.client = success.client
                    downloads?.updateClient(success.client, serverID: success.info.serverID)
                    self.updateServerInfo(success.info)
                    try? repository?.save(bookmark)
                    try? repository?.markUsed(id: bookmark.id)
                    reloadBookmarks()
                    activeServer = bookmark
                    needsRePairing = false
                    unsupportedServerBookmark = nil
                    connectionState = .connected(bookmark)
                    banner = nil
                    return

                case .identityMismatch:
                    sawIdentityMismatch = true

                case let .unauthorized(error):
                    sawUnauthorized = true
                    lastError = error
                    if bookmark.serverID != nil {
                        break connectionLoop
                    }

                case let .unsupportedServer(error):
                    sawUnsupportedServer = true
                    lastError = error
                    break connectionLoop

                case let .failure(error):
                    lastError = error
                }
            }

            if !refreshedBonjourCandidates,
               bookmark.bonjourServiceName != nil,
               let refreshed = await refreshingBonjourEndpoints(for: bookmark),
               refreshed.endpoints.contains(where: { !attemptedURLs.contains($0.url) }) {
                refreshedBonjourCandidates = true
                bookmark = refreshed
                continue
            }
            break
        }

        guard generation == connectionGeneration, !Task.isCancelled else { return }
        try? repository?.save(bookmark)
        reloadBookmarks()
        client = nil
        downloads?.updateClient(nil, serverID: nil)
        serverInfo = nil

        if sawUnsupportedServer {
            activeServer = nil
            needsRePairing = false
            unsupportedServerBookmark = bookmark
            let message = lastError?.localizedDescription
                ?? "This server is too old for this app. Update the server to continue."
            connectionState = .unsupportedServer(message)
            banner = nil
            return
        }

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

    /// Refreshes saved addresses and reconnects only when the current
    /// connection is no longer usable. Call when the app becomes active or
    /// when the network path changes.
    public func refreshConnection() async {
        guard let generation = connectedGeneration, let bookmark = activeServer else { return }
        let refreshed = await refreshingBonjourEndpoints(for: bookmark) ?? bookmark
        guard isCurrent(bookmark, generation: generation) else { return }

        do {
            let info = try await makeProbeClient(baseURL: bookmark.baseURL).serverInfo()
            guard isCurrent(bookmark, generation: generation) else { return }
            guard bookmark.serverID == nil || bookmark.serverID == info.serverID else {
                throw AppEnvironmentError.serverIdentityMismatch
            }
            updateServerInfo(info)
            persistRefresh(refreshed)
            await refreshAdvertisedEndpoints()
        } catch {
            guard isCurrent(bookmark, generation: generation) else { return }
            await connect(to: refreshed, silently: true)
        }
    }

    /// Optional discovery must never delay the switcher or overwrite later edits.
    public func refreshAdvertisedEndpoints() async {
        guard let generation = connectedGeneration, let bookmark = activeServer,
              let client, client.configuration.token != nil,
              let identity = bookmark.serverID, identity == serverInfo?.serverID else { return }
        let updated = await mergingAdvertisedEndpoints(into: bookmark, using: client)
        guard isCurrent(bookmark, generation: generation) else { return }
        persistRefresh(updated)
    }

    private func isCurrent(_ bookmark: ServerBookmark, generation: Int) -> Bool {
        !Task.isCancelled && connectedGeneration == generation && activeServer == bookmark
    }

    private func persistRefresh(_ bookmark: ServerBookmark) {
        guard bookmark != activeServer else { return }
        try? repository?.save(bookmark)
        reloadBookmarks()
        activeServer = bookmark
        connectionState = .connected(bookmark)
    }

    /// Refreshes the advertised server capabilities without reconnecting.
    ///
    /// The server recomputes conversion readiness on every request, so the
    /// cached capability list goes stale as soon as the server loses the
    /// ability to transcode. The download manager reports that condition and
    /// this refresh picks up the new list.
    public func refreshServerInfo() async {
        guard let generation = connectedGeneration, let bookmark = activeServer, let client,
              let info = try? await client.serverInfo(),
              isCurrent(bookmark, generation: generation),
              bookmark.serverID == nil || bookmark.serverID == info.serverID else { return }
        updateServerInfo(info)
    }

    /// Stores the server info and records the server version and capability
    /// version when the server does not meet the client's requirements.
    private func updateServerInfo(_ info: ServerInfo?) {
        serverInfo = info
        if let info {
            ServerCapabilityCompatibility.logMismatchIfNeeded(serverInfo: info)
        }
    }

    /// Reads the server info of a paired client. An unsupported server is
    /// surfaced instead of being paired with.
    private func readServerInfo(
        using client: LumaBadgerAPIClient,
        bookmark: ServerBookmark
    ) async throws -> ServerInfo? {
        let generation = connectionGeneration
        do {
            return try await client.serverInfo()
        } catch let error as APIError where error.isUnsupportedServer {
            guard generation == connectionGeneration, !Task.isCancelled else { throw CancellationError() }
            unsupportedServerBookmark = bookmark
            connectionState = .unsupportedServer(error.localizedDescription)
            banner = nil
            throw error
        } catch {
            return nil
        }
    }

    /// Retries the connection to a server that asked for an update.
    public func retryUnsupportedServer() async {
        guard let bookmark = unsupportedServerBookmark else { return }
        await connect(to: bookmark)
    }

    private func raceConnections(
        to endpoints: [ServerEndpoint],
        on bookmark: ServerBookmark,
        token: String?,
        preferredEndpointID: UUID?
    ) async -> ConnectionRaceOutcome {
        guard !endpoints.isEmpty else {
            return ConnectionRaceOutcome(
                result: .failure(AppEnvironmentError.noReachableEndpoint),
                failedEndpoints: []
            )
        }

        var outcomes: [Int: ConnectionAttemptResult] = [:]
        let preferred = ConnectionPreference.index(
            in: endpoints, context: selectionContext(for: bookmark), explicit: preferredEndpointID
        )
        var preference = ConnectionPreference(preferred: preferred)
        let deadline = ContinuousClock.now + .milliseconds(500)
        let winner: ConnectionAttemptResult? = await withTaskGroup(
            of: (Int, ConnectionAttemptResult)?.self,
            returning: ConnectionAttemptResult?.self
        ) { group in
            if preferred != nil && endpoints.count > 1 {
                group.addTask {
                    try? await Task.sleep(until: deadline, clock: .continuous)
                    return nil
                }
            }
            for (index, endpoint) in endpoints.enumerated() {
                group.addTask { [weak self] in
                    guard let self else {
                        return (index, ConnectionAttemptResult.failure(CancellationError()))
                    }
                    let result = await self.attemptConnection(
                        to: endpoint,
                        on: bookmark,
                        token: token
                    )
                    return (index, result)
                }
            }

            defer { group.cancelAll() }
            while let event = await group.next() {
                guard !Task.isCancelled else { return nil }
                let selected: Int?
                if let (index, result) = event {
                    outcomes[index] = result
                    if case .success = result {
                        selected = preference.succeeded(index)
                    } else {
                        selected = preference.failed(index)
                    }
                } else {
                    selected = preference.expired()
                }
                if let selected { return outcomes[selected] }
                if outcomes.count == endpoints.count { break }
            }
            return nil
        }

        let resolved = endpoints.indices.compactMap { index in
            outcomes[index].map { (endpoints[index], $0) }
        }
        let failedEndpoints: [ServerEndpoint] = resolved.compactMap { endpoint, result in
            if case .success = result { return nil }
            return endpoint
        }

        if let winner {
            return ConnectionRaceOutcome(result: winner, failedEndpoints: failedEndpoints)
        }

        let unsupported = resolved.first { _, result in
            if case .unsupportedServer = result { return true }
            return false
        }
        let unauthorized = resolved.first { _, result in
            if case .unauthorized = result { return true }
            return false
        }
        let mismatch = resolved.first { _, result in
            if case .identityMismatch = result { return true }
            return false
        }
        let failure = resolved.first { _, result in
            if case .failure = result { return true }
            return false
        }

        let result = unsupported?.1
            ?? unauthorized?.1
            ?? mismatch?.1
            ?? failure?.1
            ?? .failure(AppEnvironmentError.noReachableEndpoint)
        return ConnectionRaceOutcome(result: result, failedEndpoints: failedEndpoints)
    }

    private func attemptConnection(
        to endpoint: ServerEndpoint,
        on bookmark: ServerBookmark,
        token: String?
    ) async -> ConnectionAttemptResult {
        do {
            let probe = makeProbeClient(baseURL: endpoint.url)
            let info = try await probe.serverInfo()

            if let expectedID = bookmark.serverID,
               expectedID != info.serverID {
                return .identityMismatch
            }

            if let token {
                // Keep speculative requests isolated from the active client's
                // unauthorized handler. Only send credentials after identity matches.
                guard bookmark.serverID != nil else { return .identityMismatch }
                _ = try await makeProbeClient(baseURL: endpoint.url, token: token).sources()
            }
            let client = makeClient(
                configuration: APIConfiguration(baseURL: endpoint.url, token: token)
            )

            var connected = bookmark
            _ = connected.setActiveEndpoint(id: endpoint.id)
            connected.recordEndpointResult(id: endpoint.id, succeeded: true)
            connected.serverID = info.serverID
            connected.lastUsedAt = Date()
            return .success(bookmark: connected, client: client, info: info)
        } catch let error as APIError where error.isUnsupportedServer {
            return .unsupportedServer(error)
        } catch let error as APIError where error.isUnauthorized {
            return .unauthorized(error)
        } catch {
            return .failure(error)
        }
    }

    public func connect(to address: URL) async {
        let bookmark = ServerBookmark(name: address.host ?? address.absoluteString, baseURL: address)
        await connect(to: bookmark, silently: true)
    }

    private func invalidateConnectionAttempts() {
        connectionGeneration += 1
        connectionTask?.cancel()
        connectionTask = nil
        connectionTaskID = nil
    }

    public func disconnect() {
        invalidateConnectionAttempts()
        client = nil
        downloads?.updateClient(nil, serverID: nil)
        serverInfo = nil
        activeServer = nil
        needsRePairing = false
        unsupportedServerBookmark = nil
        connectionState = .disconnected
    }

    private func makeClient(configuration: APIConfiguration) -> LumaBadgerAPIClient {
        let generation = connectionGeneration
        return LumaBadgerAPIClient(
            configuration: configuration,
            onUnauthorized: { [weak self] in
                Task { @MainActor in
                    guard let self, self.connectedGeneration == generation,
                          self.client?.configuration == configuration else { return }
                    self.handleUnauthorized()
                }
            }
        )
    }

    private func makeProbeClient(baseURL: URL, token: String? = nil) -> LumaBadgerAPIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 4
        configuration.timeoutIntervalForResource = 6
        return LumaBadgerAPIClient(
            configuration: APIConfiguration(baseURL: baseURL, token: token),
            session: sessionProvider(configuration),
            requestTimeout: configuration.timeoutIntervalForRequest
        )
    }

    private func selectionContext(for bookmark: ServerBookmark) -> ServerEndpointSelectionContext {
        if networkContext.isSatisfied {
            return ServerEndpointSelectionContext(
                isLocalNetworkAvailable: networkContext.isLocal,
                isExpensive: networkContext.isExpensive,
                isConstrained: networkContext.isConstrained
            )
        }
        let kind = bookmark.activeEndpoint?.kind
        return kind == .external ? .remoteNetwork : .localNetwork
    }

    private func startNetworkMonitoring() {
        guard !hasStartedPathMonitor else { return }
        hasStartedPathMonitor = true
        pathMonitor.pathUpdateHandler = { [weak self] path in
            let update = NetworkPathContext(
                isSatisfied: path.status == .satisfied,
                isLocal: path.usesInterfaceType(.wifi)
                    || path.usesInterfaceType(.wiredEthernet),
                isExpensive: path.isExpensive,
                isConstrained: path.isConstrained
            )
            Task { @MainActor [weak self] in
                await self?.networkPathDidChange(update)
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "lumabadger.network-path"))
    }

    private func networkPathDidChange(_ update: NetworkPathContext) async {
        let previous = lastNetworkPathSignature
        networkContext = update
        lastNetworkPathSignature = update.signature
        guard previous != nil, previous != update.signature else { return }
        await refreshConnection()
    }

    private func refreshingBonjourEndpoints(for bookmark: ServerBookmark) async -> ServerBookmark? {
        var updated = bookmark
        var changed = false

        if updated.bonjourServiceName == nil,
           let serverID = updated.serverID,
           let discovered = discoveredServers.first(where: { $0.serverID == serverID }) {
            updated.bonjourServiceName = discovered.serviceName
            updated.bonjourDomain = discovered.domain
            changed = true
        }

        guard let serviceName = updated.bonjourServiceName,
              let domain = updated.bonjourDomain,
              let resolution = await resolver.resolve(
                  serviceName: serviceName,
                  domain: domain
              ) else {
            return changed ? updated : nil
        }

        for candidate in resolution.endpointCandidates() {
            if let index = updated.endpoints.firstIndex(where: { $0.url == candidate.url }) {
                if updated.endpoints[index].kind != candidate.kind
                    || updated.endpoints[index].label != candidate.label {
                    updated.endpoints[index].kind = candidate.kind
                    updated.endpoints[index].label = candidate.label
                    changed = true
                }
                continue
            }

            guard let info = try? await makeProbeClient(baseURL: candidate.url).serverInfo() else {
                continue
            }
            if let expectedID = updated.serverID,
               expectedID != info.serverID {
                continue
            }

            updated.addEndpoint(
                url: candidate.url,
                kind: candidate.kind,
                label: candidate.label
            )
            changed = true
        }

        return changed ? updated : nil
    }

    private func handleUnauthorized() {
        guard isConnected else { return }
        client = nil
        downloads?.updateClient(nil, serverID: nil)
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
        bonjourServiceName: String? = nil,
        bonjourDomain: String? = nil,
        pin: String,
        deviceName: String? = nil
    ) async throws {
        let deviceName = resolvedDeviceName(deviceName)
        let generation = connectionGeneration
        let pairingClient = LumaBadgerAPIClient(configuration: APIConfiguration(baseURL: baseURL))
        let response = try await pairingClient.pair(pin: pin, deviceName: deviceName)
        guard generation == connectionGeneration, !Task.isCancelled else { throw CancellationError() }

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmedName.isEmpty ? (baseURL.host ?? "LumaBadger") : trimmedName

        var candidates = endpoints
        if !candidates.contains(where: { $0.url == baseURL }) {
            candidates.insert(ServerEndpoint(url: baseURL, kind: .manual), at: 0)
        }

        var bookmark = bookmarks.first { $0.baseURL == baseURL }
            ?? ServerBookmark(name: resolvedName, baseURL: baseURL, endpoints: candidates)
        bookmark.name = resolvedName
        bookmark.bonjourServiceName = bonjourServiceName ?? bookmark.bonjourServiceName
        bookmark.bonjourDomain = bonjourDomain ?? bookmark.bonjourDomain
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
        bookmark.deviceID = response.id
        bookmark.lastUsedAt = Date()

        let info = try await readServerInfo(using: pairingClient, bookmark: bookmark)
        guard generation == connectionGeneration, !Task.isCancelled else { throw CancellationError() }
        guard PairingServerIdentity.isConsistent(
            pairingServerID: response.serverID,
            probedServerID: info?.serverID
        ) else {
            throw AppEnvironmentError.serverIdentityMismatch
        }
        bookmark.serverID = PairingServerIdentity.resolvedIdentity(
            pairingServerID: response.serverID,
            probedServerID: info?.serverID,
            storedServerID: bookmark.serverID
        )

        try tokenStore.saveToken(response.clientToken, for: bookmark.id)
        try repository?.save(bookmark)
        invalidateConnectionAttempts()
        let client = makeClient(
            configuration: APIConfiguration(baseURL: baseURL, token: response.clientToken)
        )
        self.client = client
        downloads?.updateClient(client, serverID: bookmark.serverID)
        updateServerInfo(info)
        reloadBookmarks()
        activeServer = bookmark
        needsRePairing = false
        unsupportedServerBookmark = nil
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
        let generation = connectionGeneration
        let pairingClient = LumaBadgerAPIClient(configuration: APIConfiguration(baseURL: bookmark.baseURL))
        let response = try await pairingClient.pair(pin: pin, deviceName: deviceName)
        guard generation == connectionGeneration, !Task.isCancelled else { throw CancellationError() }
        var updated = bookmark
        updated.deviceID = response.id
        updated.lastUsedAt = Date()

        let info = try await readServerInfo(using: pairingClient, bookmark: updated)
        guard generation == connectionGeneration, !Task.isCancelled else { throw CancellationError() }
        guard PairingServerIdentity.isConsistent(
            pairingServerID: response.serverID,
            probedServerID: info?.serverID
        ) else {
            throw AppEnvironmentError.serverIdentityMismatch
        }
        updated.serverID = PairingServerIdentity.resolvedIdentity(
            pairingServerID: response.serverID,
            probedServerID: info?.serverID,
            storedServerID: updated.serverID
        )

        try tokenStore.saveToken(response.clientToken, for: updated.id)
        try repository?.save(updated)
        invalidateConnectionAttempts()
        let client = makeClient(
            configuration: APIConfiguration(baseURL: updated.baseURL, token: response.clientToken)
        )
        self.client = client
        downloads?.updateClient(client, serverID: updated.serverID)
        updateServerInfo(info)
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
        using client: LumaBadgerAPIClient
    ) async -> ServerBookmark {
        switch await endpointLookup(client) {
        case .advertised(let response):
            return AdvertisedEndpointMerger.merged(into: bookmark, advertised: response)
        case .noneAdvertised:
            ServerDiagnostics.logNoAdvertisedEndpoints()
            return bookmark
        case .failed(let error):
            ServerDiagnostics.logEndpointLookupFailure(error)
            return bookmark
        }
    }
}
