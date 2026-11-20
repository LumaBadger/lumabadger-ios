import Foundation
import Observation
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

    public var errorDescription: String? {
        switch self {
        case let .unableToResolve(name):
            return "Could not resolve \(name) on the local network."
        case .invalidAddress:
            return "Enter a valid host name or IP address."
        }
    }
}

public struct PairingTarget: Identifiable, Sendable {
    public let id = UUID()
    public let name: String
    public let baseURL: URL
    public let existingBookmark: ServerBookmark?

    public init(name: String, baseURL: URL, existingBookmark: ServerBookmark? = nil) {
        self.name = name
        self.baseURL = baseURL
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
    public var banner: String?

    public let deviceName: String

    private let repository: BookmarkRepository?
    private let tokenStore: any TokenStore
    private let discovery: BonjourDiscovery
    private let resolver = BonjourResolver()
    private var discoveryTask: Task<Void, Never>?

    public init(
        database: AppDatabase? = try? AppDatabase.makeDefault(),
        tokenStore: any TokenStore = KeychainTokenStore(),
        discovery: BonjourDiscovery = BonjourDiscovery(),
        deviceName: String = AppEnvironment.defaultDeviceName
    ) {
        self.repository = database.map(BookmarkRepository.init(database:))
        if let database {
            self.downloads = DownloadManager(database: database)
        } else {
            self.downloads = nil
        }
        self.tokenStore = tokenStore
        self.discovery = discovery
        self.deviceName = deviceName
    }

    public static var defaultDeviceName: String {
        #if os(iOS)
        return "OpenVideo on iPhone"
        #else
        return "OpenVideo for Mac"
        #endif
    }

    public var isConnected: Bool {
        if case .connected = connectionState { return true }
        return false
    }

    public var savedBookmarks: [ServerBookmark] { bookmarks }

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
            bookmarks = try repository.all()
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

    public func resolve(_ server: DiscoveredServer) async -> URL? {
        await resolver.resolve(serviceName: server.serviceName, domain: server.domain)
    }

    // MARK: - Connection

    public func connect(to bookmark: ServerBookmark, silently: Bool = false) async {
        connectionState = .connecting(bookmark.baseURL)
        do {
            let token = try tokenStore.token(for: bookmark.id)
            let client = OpenVideoAPIClient(
                configuration: APIConfiguration(baseURL: bookmark.baseURL, token: token)
            )
            let info = try await client.serverInfo()
            self.client = client
            self.serverInfo = info
            self.activeServer = bookmark
            connectionState = .connected(bookmark)
            try? repository?.markUsed(id: bookmark.id)
            reloadBookmarks()
        } catch {
            client = nil
            serverInfo = nil
            activeServer = nil
            connectionState = .failed(error.localizedDescription)
            if !silently {
                banner = error.localizedDescription
            }
        }
    }

    public func connect(to address: URL) async {
        let bookmark = ServerBookmark(name: address.host ?? address.absoluteString, baseURL: address)
        await connect(to: bookmark, silently: true)
    }

    public func disconnect() {
        client = nil
        serverInfo = nil
        activeServer = nil
        connectionState = .disconnected
    }

    // MARK: - Pairing

    /// Pairs a new address with its 6-digit PIN, stores the token in the
    /// Keychain and persists a bookmark.
    public func pairAndSave(name: String, baseURL: URL, pin: String) async throws {
        let pairingClient = OpenVideoAPIClient(configuration: APIConfiguration(baseURL: baseURL))
        let response = try await pairingClient.pair(pin: pin, deviceName: deviceName)

        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let resolvedName = trimmedName.isEmpty ? (response.serverName ?? baseURL.host ?? "OpenVideo") : trimmedName

        var bookmark = bookmarks.first { $0.baseURL == baseURL }
            ?? ServerBookmark(name: resolvedName, baseURL: baseURL)
        bookmark.name = resolvedName
        bookmark.lastUsedAt = Date()

        try tokenStore.saveToken(response.clientToken, for: bookmark.id)
        try repository?.save(bookmark)
        reloadBookmarks()

        let client = OpenVideoAPIClient(
            configuration: APIConfiguration(baseURL: baseURL, token: response.clientToken)
        )
        self.client = client
        serverInfo = try? await client.serverInfo()
        activeServer = bookmark
        connectionState = .connected(bookmark)
        banner = nil
    }

    /// Re-pairs an existing bookmark (for example after the server rotated
    /// its client tokens).
    public func pairExisting(_ bookmark: ServerBookmark, pin: String) async throws {
        let pairingClient = OpenVideoAPIClient(configuration: APIConfiguration(baseURL: bookmark.baseURL))
        let response = try await pairingClient.pair(pin: pin, deviceName: deviceName)
        try tokenStore.saveToken(response.clientToken, for: bookmark.id)
        try repository?.save(bookmark)
        reloadBookmarks()

        let client = OpenVideoAPIClient(
            configuration: APIConfiguration(baseURL: bookmark.baseURL, token: response.clientToken)
        )
        self.client = client
        serverInfo = try? await client.serverInfo()
        activeServer = bookmark
        connectionState = .connected(bookmark)
        banner = nil
    }
}
