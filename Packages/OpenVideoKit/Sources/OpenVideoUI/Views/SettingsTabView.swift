#if canImport(UIKit)
import SwiftUI
import OpenVideoCore

public struct SettingsTabView: View {
    @Environment(AppEnvironment.self) private var app
    @AppStorage("streamingQuality") private var qualityRawValue = StreamingQuality.original.rawValue
    @State private var showingPairing = false

    public init() {}

    public var body: some View {
        NavigationStack {
            Form {
                Section("Connection") {
                    if let server = app.activeServer {
                        LabeledContent("Server", value: server.name)
                        LabeledContent("Address", value: server.baseURL.absoluteString)
                        Button("Re-pair…") { showingPairing = true }
                        Button("Disconnect", role: .destructive) { app.disconnect() }
                    } else {
                        Text("Not connected")
                            .foregroundStyle(.secondary)
                    }
                }

                Section("Playback") {
                    Picker("Streaming Quality", selection: $qualityRawValue) {
                        ForEach(StreamingQuality.allCases) { quality in
                            Text(quality.title).tag(quality.rawValue)
                        }
                    }
                }

                Section("Saved Servers") {
                    if app.savedBookmarks.isEmpty {
                        Text("No saved servers.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(app.savedBookmarks) { bookmark in
                        LabeledContent(bookmark.name, value: bookmark.baseURL.host() ?? bookmark.baseURL.absoluteString)
                    }
                    .onDelete { offsets in
                        for index in offsets {
                            app.forget(app.savedBookmarks[index])
                        }
                    }
                }

                Section("About") {
                    LabeledContent("App", value: "OpenVideo")
                    LabeledContent("Version", value: "1.0")
                    Text("Free and open source. Tips never unlock features.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Settings")
            .sheet(isPresented: $showingPairing) {
                if let server = app.activeServer {
                    PairingSheet(
                        target: PairingTarget(
                            name: server.name,
                            baseURL: server.baseURL,
                            existingBookmark: server
                        )
                    )
                }
            }
        }
    }
}
#endif
