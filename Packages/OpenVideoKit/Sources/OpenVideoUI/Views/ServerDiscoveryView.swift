#if canImport(UIKit)
import SwiftUI
import OpenVideoCore

public struct ServerDiscoveryView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var showingManualEntry = false
    @State private var pairingTarget: PairingTarget?
    @State private var resolvingServerID: String?

    public init() {}

    public var body: some View {
        List {
            if case let .failed(message) = app.connectionState {
                Section {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
            }

            Section {
                if app.discoveredServers.isEmpty {
                    HStack(spacing: 12) {
                        if app.isDiscovering {
                            ProgressView()
                        }
                        Text(app.isDiscovering ? "Searching your network…" : "No servers found yet.")
                            .foregroundStyle(.secondary)
                    }
                } else {
                    ForEach(app.discoveredServers) { server in
                        discoveredRow(server)
                    }
                }
            } header: {
                Text("On This Network")
            } footer: {
                Text("OpenVideo finds nearby servers over Bonjour. Use manual entry for Tailscale, VPN, or remote HTTPS.")
            }

            Section("Saved Servers") {
                if app.savedBookmarks.isEmpty {
                    Text("No saved servers yet.")
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(app.savedBookmarks) { bookmark in
                        savedRow(bookmark)
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            app.forget(app.savedBookmarks[index])
                        }
                    }
                }
            }

            Section {
                Button {
                    showingManualEntry = true
                } label: {
                    Label("Add Server Manually", systemImage: "plus.circle")
                }
            }
        }
        .navigationTitle("Servers")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    showingManualEntry = true
                } label: {
                    Image(systemName: "plus")
                }
                .accessibilityLabel("Add server manually")
            }
            ToolbarItem(placement: .topBarLeading) {
                Button {
                    app.startDiscovery()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .accessibilityLabel("Refresh local servers")
            }
        }
        .sheet(isPresented: $showingManualEntry) {
            ManualServerSheet()
        }
        .sheet(item: $pairingTarget) { target in
            PairingSheet(target: target)
        }
        .alert("Connection Issue", isPresented: bannerBinding) {
            Button("OK") { app.banner = nil }
        } message: {
            Text(app.banner ?? "")
        }
    }

    private var bannerBinding: Binding<Bool> {
        Binding(
            get: { app.banner != nil },
            set: { isPresented in
                if !isPresented { app.banner = nil }
            }
        )
    }

    @ViewBuilder
    private func discoveredRow(_ server: DiscoveredServer) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(server.displayName)
                    .font(.headline)
                Text("Bonjour \(server.domain)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if resolvingServerID == server.id {
                ProgressView()
            } else {
                Button("Pair") {
                    resolveAndPair(server)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Pair with \(server.displayName)")
            }
        }
    }

    @ViewBuilder
    private func savedRow(_ bookmark: ServerBookmark) -> some View {
        Button {
            Task { await app.connect(to: bookmark) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: connectionSymbol(for: bookmark))
                    .foregroundStyle(app.activeServer?.id == bookmark.id ? Color.accentColor : .secondary)
                VStack(alignment: .leading, spacing: 3) {
                    Text(bookmark.name)
                        .font(.headline)
                    Text(bookmark.baseURL.absoluteString)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                if app.connectionState == .connecting(bookmark.baseURL) {
                    ProgressView()
                } else if app.activeServer?.id == bookmark.id {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundStyle(Color.accentColor)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Re-pair…") {
                pairingTarget = PairingTarget(
                    name: bookmark.name,
                    baseURL: bookmark.baseURL,
                    existingBookmark: bookmark
                )
            }
            Button("Forget Server", role: .destructive) {
                app.forget(bookmark)
            }
        }
    }

    private func connectionSymbol(for bookmark: ServerBookmark) -> String {
        if app.activeServer?.id == bookmark.id {
            return "dot.radiowaves.left.and.right"
        }
        let scheme = bookmark.baseURL.scheme ?? "http"
        return scheme == "https" ? "lock.shield" : "wifi"
    }

    @MainActor
    private func resolveAndPair(_ server: DiscoveredServer) {
        resolvingServerID = server.id
        Task {
            defer { resolvingServerID = nil }
            guard let url = await app.resolve(server) else {
                app.banner = AppEnvironmentError.unableToResolve(server.displayName).localizedDescription
                return
            }
            pairingTarget = PairingTarget(name: server.displayName, baseURL: url)
        }
    }
}
#endif
