#if canImport(UIKit)
import SwiftUI
import LumaBadgerCore

/// Compact connection header with a server switcher menu.
public struct ConnectionStatusHeader: View {
    @Environment(AppEnvironment.self) private var app
    let openSwitcher: () -> Void

    public init(openSwitcher: @escaping () -> Void) {
        self.openSwitcher = openSwitcher
    }

    public var body: some View {
        Button(action: openSwitcher) {
            HStack(spacing: 6) {
                Circle()
                    .fill(isConnected ? Color.green : Color.orange)
                    .frame(width: 8, height: 8)
                Text(app.activeServer?.name ?? "Select Server")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(.regularMaterial, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Server: \(app.activeServer?.name ?? "none"). Tap to switch.")
    }

    private var isConnected: Bool {
        if case .connected = app.connectionState { return true }
        return false
    }
}

public struct ServerSwitcherView: View {
    @Environment(AppEnvironment.self) private var app
    @Binding private var isPresented: Bool
    @State private var selection: ServerBookmark?
    @State private var showingManualEntry = false

    public init(isPresented: Binding<Bool>) {
        _isPresented = isPresented
    }

    public var body: some View {
        NavigationStack {
            List {
                Section("Saved Servers") {
                    if app.savedBookmarks.isEmpty {
                        Text("No saved servers yet.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(app.savedBookmarks) { bookmark in
                        Button {
                            guard selection == nil else { return }
                            selection = bookmark
                        } label: {
                            HStack {
                                if selection?.id == bookmark.id {
                                    ProgressView()
                                } else {
                                    Image(systemName: app.activeServer?.id == bookmark.id ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(app.activeServer?.id == bookmark.id ? Color.accentColor : .secondary)
                                }
                                VStack(alignment: .leading) {
                                    Text(bookmark.name)
                                        .foregroundStyle(.primary)
                                    Text(bookmark.baseURL.absoluteString)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }

                        if app.isConnected, app.activeServer?.id == bookmark.id {
                            Button("Disconnect", role: .destructive) {
                                app.disconnect()
                                isPresented = false
                            }
                        }
                    }
                }

                Section {
                    Button {
                        showingManualEntry = true
                    } label: {
                        Label("Add Another Server", systemImage: "plus.circle")
                    }
                }

                if case .unsupportedServer(let message) = app.connectionState {
                    Section { Text(message).foregroundStyle(.orange) }
                } else if let banner = app.banner {
                    Section {
                        Text(banner)
                            .foregroundStyle(.orange)
                    }
                }
            }
            .disabled(selection != nil)
            .task(id: selection?.id) {
                guard let selection else { return }
                await app.connect(to: selection)
                guard !Task.isCancelled, isPresented else { return }
                self.selection = nil
                if case .connected(let server) = app.connectionState, server.id == selection.id {
                    isPresented = false
                }
            }
            .navigationTitle("Servers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { isPresented = false }
                }
            }
            .sheet(isPresented: $showingManualEntry) {
                ManualServerSheet()
            }
        }
    }
}
#endif
