#if canImport(UIKit)
import SwiftUI
import LumaBadgerCore

public struct BrowseTabView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var path: [BrowseLocation] = []

    @State private var showingSwitcher = false

    public init() {}

    public var body: some View {
        NavigationStack(path: $path) {
            Group {
                if case let .unsupportedServer(message) = app.connectionState {
                    ServerUpdateRequiredView(message: message) {
                        Task { await app.retryUnsupportedServer() }
                    }
                } else if let client = app.client, let server = app.activeServer {
                    FileBrowserView(client: client, location: .path("/"))
                        .id(server.id)
                } else {
                    ServerDiscoveryView()
                }
            }
            .navigationDestination(for: BrowseLocation.self) { location in
                if let client = app.client {
                    FileBrowserView(client: client, location: location)
                }
            }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    if app.isConnected {
                        ConnectionStatusHeader { showingSwitcher = true }
                    }
                }
            }
        }
        // The toolbar header disappears while connecting and the browser changes
        // identity on success. Keep the presentation alive across both changes.
        .sheet(isPresented: $showingSwitcher) {
            ServerSwitcherView(isPresented: $showingSwitcher)
        }
        .onChange(of: app.activeServer?.id, initial: true) { _, serverID in
            restorePath(for: serverID)
        }
        .onChange(of: path) { _, newPath in
            guard let serverID = app.activeServer?.id else { return }
            BrowsePathStore.save(newPath, serverID: serverID)
        }
    }

    private func restorePath(for serverID: UUID?) {
        guard let serverID else {
            path = []
            return
        }
        path = BrowsePathStore.load(serverID: serverID)
    }
}

/// Remembers the folder trail the user last browsed for each saved server so
/// launch can return to it.
private enum BrowsePathStore {
    private static let keyPrefix = "lumabadger.browsePath."

    static func load(serverID: UUID) -> [BrowseLocation] {
        guard let data = UserDefaults.standard.data(forKey: key(serverID)),
              let decoded = try? JSONDecoder().decode([BrowseLocation].self, from: data) else {
            return []
        }
        return decoded
    }

    static func save(_ path: [BrowseLocation], serverID: UUID) {
        let storageKey = key(serverID)
        guard !path.isEmpty else {
            UserDefaults.standard.removeObject(forKey: storageKey)
            return
        }
        guard let data = try? JSONEncoder().encode(path) else { return }
        UserDefaults.standard.set(data, forKey: storageKey)
    }

    private static func key(_ serverID: UUID) -> String {
        keyPrefix + serverID.uuidString
    }
}
#endif
