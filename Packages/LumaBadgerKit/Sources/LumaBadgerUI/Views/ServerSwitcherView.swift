#if canImport(UIKit)
import SwiftUI
import LumaBadgerCore

/// Compact connection header with a server switcher menu.
public struct ConnectionStatusHeader: View {
    @Environment(AppEnvironment.self) private var app
    @State private var showingSwitcher = false

    public init() {}

    public var body: some View {
        Button {
            showingSwitcher = true
        } label: {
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
        .sheet(isPresented: $showingSwitcher) {
            ServerSwitcherView()
        }
    }

    private var isConnected: Bool {
        if case .connected = app.connectionState { return true }
        return false
    }
}

public struct ServerSwitcherView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var showingManualEntry = false

    public init() {}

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
                            Task {
                                await app.connect(to: bookmark)
                                if app.isConnected { dismiss() }
                            }
                        } label: {
                            HStack {
                                Image(systemName: app.activeServer?.id == bookmark.id ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(app.activeServer?.id == bookmark.id ? Color.accentColor : .secondary)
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
                                dismiss()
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

                if let banner = app.banner {
                    Section {
                        Text(banner)
                            .foregroundStyle(.orange)
                    }
                }
            }
            .navigationTitle("Servers")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .sheet(isPresented: $showingManualEntry) {
                ManualServerSheet()
            }
        }
    }
}
#endif
