#if canImport(UIKit)
import SwiftUI
import LumaBadgerCore
import LumaBadgerStorage

public struct SettingsTabView: View {
    @Environment(AppEnvironment.self) private var app
    @AppStorage("streamingQuality") private var qualityRawValue = StreamingQuality.original.rawValue
    @AppStorage(DownloadQuality.conversionQualityDefaultsKey) private var conversionQualityRawValue = DownloadQuality.original.rawValue
    @AppStorage(DownloadManager.wifiOnlyDownloadsDefaultsKey) private var wifiOnlyDownloads = false
    @State private var showingPairing = false
    @State private var showingTips = false
    @State private var clearingHistory = false
    @State private var historyCleared = false
    @State private var pendingQualityRawValue: String?
    @State private var activeAlert: SettingsAlert?
    @State private var cache = LocalCacheViewModel()

    private enum SettingsAlert: Identifiable {
        case clearCache
        case clearHistory
        case quality
        case historyError(String)

        var id: String {
            switch self {
            case .clearCache: "clearCache"
            case .clearHistory: "clearHistory"
            case .quality: "quality"
            case .historyError(let message): "historyError-\(message)"
            }
        }

        var title: String {
            switch self {
            case .clearCache: "Clear Cached Data?"
            case .clearHistory: "Clear Watch History?"
            case .quality: "Use HLS Streaming?"
            case .historyError: "Could Not Clear History"
            }
        }

        var message: String {
            switch self {
            case .clearCache:
                "Cached thumbnails and network responses will be removed. Downloads, saved servers, and watch history are kept."
            case .clearHistory:
                "This will clear watch progress for this device on the connected server. Other paired devices are unaffected."
            case .quality:
                "An explicit quality uses HLS and limits video height. The server can copy compatible streams that fit the limit. Smaller videos keep their resolution."
            case .historyError(let message):
                message
            }
        }
    }

    private var qualitySelection: Binding<String> {
        Binding(
            get: { qualityRawValue },
            set: { newValue in
                if newValue == StreamingQuality.original.rawValue {
                    qualityRawValue = newValue
                    pendingQualityRawValue = nil
                } else {
                    pendingQualityRawValue = newValue
                    activeAlert = .quality
                }
            }
        )
    }

    private var pendingQualityTitle: String {
        guard
            let pendingQualityRawValue,
            let quality = StreamingQuality(rawValue: pendingQualityRawValue)
        else {
            return "Use HLS Transcoding"
        }
        return "Use \(quality.title)"
    }

    public init() {}

    public var body: some View {
        NavigationStack {
            Form {
                Section("Connection") {
                    if let server = app.activeServer {
                        LabeledContent("Server", value: server.name)
                        NavigationLink {
                            ConnectionAddressesView(bookmarkID: server.id)
                        } label: {
                            LabeledContent(
                                "Connection Address",
                                value: server.activeEndpoint?.displayName
                                    ?? server.baseURL.absoluteString
                            )
                        }
                        Button("Re-pair…") { showingPairing = true }
                        Button("Disconnect", role: .destructive) { app.disconnect() }
                    } else {
                        Text("Not connected")
                            .foregroundStyle(.secondary)
                    }
                }

                if app.needsRePairing, let server = app.activeServer {
                    Section {
                        Label(
                            "This server no longer accepts the saved pairing. Re-pair to continue.",
                            systemImage: "key.slash"
                        )
                        .foregroundStyle(.orange)
                        Button("Re-pair \(server.name)…") { showingPairing = true }
                    }
                }

                Section("Playback") {
                    if app.supportsExplicitStreamingQuality {
                        Picker("Streaming Quality", selection: qualitySelection) {
                            ForEach(StreamingQuality.allCases) { quality in
                                Text(quality.title).tag(quality.rawValue)
                            }
                        }
                    } else {
                        LabeledContent("Streaming Quality", value: "Original")
                        Text("This server does not support explicit 480p, 720p, or 1080p streaming quality, so it streams the original file.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                if app.supportsDownloadJobs {
                    Section {
                        if app.supportsDownloadQualityRenditions {
                            Picker("Conversion Quality", selection: $conversionQualityRawValue) {
                                ForEach(DownloadQuality.allCases) { quality in
                                    Text(quality.title).tag(quality.rawValue)
                                }
                            }
                        } else {
                            LabeledContent("Conversion Quality", value: "Original")
                            Text("This server does not support explicit 480p, 720p, or 1080p downloads. Playable files download as the original, and only formats this device cannot play are converted.")
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    } header: {
                        Text("Offline Downloads")
                    } footer: {
                        if app.supportsDownloadQualityRenditions {
                            Text("Applies to new video downloads. A selected height is a maximum: files above it are scaled down, while smaller files keep their source resolution.")
                        } else {
                            Text("Original downloads directly when possible. Unsupported formats are converted by the server at its source resolution.")
                        }
                    }
                }

                Section {
                    Toggle("Wi-Fi Only", isOn: $wifiOnlyDownloads)
                        .onChange(of: wifiOnlyDownloads) { _, wifiOnly in
                            app.downloads?.setAllowsCellularDownloads(!wifiOnly)
                        }
                } header: {
                    Text("Download Network")
                } footer: {
                    Text("When enabled, new downloads wait for Wi-Fi. Tasks already running keep their current connection.")
                }

                Section {
                    LabeledContent("Cached Thumbnails", value: MediaFormatting.bytes(cache.thumbnailBytes))
                    LabeledContent("Network Cache", value: MediaFormatting.bytes(cache.networkBytes))
                    Button("Clear Cache", role: .destructive) {
                        activeAlert = .clearCache
                    }
                    .disabled(cache.totalBytes == 0 || cache.isClearing)
                    if cache.isClearing {
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Clearing cache…")
                                .foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    Text("Storage & Cache")
                } footer: {
                    Text("Removes cached thumbnails and network responses from this device. Downloads, saved servers, and watch history are not removed.")
                }

                Section {
                    Button(role: .destructive) {
                        activeAlert = .clearHistory
                    } label: {
                        HStack {
                            Label("Clear Watch History", systemImage: "clock.arrow.circlepath")
                            Spacer()
                            if clearingHistory {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(app.client == nil || clearingHistory)
                } header: {
                    Text("Watch History")
                } footer: {
                    if historyCleared {
                        Text("Watch history cleared on the server.")
                    } else {
                        Text("Clears only this device’s watch progress on the connected server.")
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

                Section("Support LumaBadger") {
                    Button {
                        showingTips = true
                    } label: {
                        Label("Tip Jar", systemImage: "heart.fill")
                    }
                    Text("Tips are voluntary and never unlock features.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("About") {
                    LabeledContent("App", value: LumaBadgerUIInfo.appName)
                    LabeledContent("Version", value: LumaBadgerUIInfo.versionDisplay)
                    LabeledContent("License", value: "Apache 2.0")
                    Link("Privacy Policy", destination: LumaBadgerUIInfo.privacyPolicyURL)
                    Link("Support", destination: LumaBadgerUIInfo.supportURL)
                    NavigationLink("Third-Party Licenses") {
                        ThirdPartyLicensesView()
                    }
                }
            }
            .navigationTitle("Settings")
            .task {
                await cache.refresh()
            }
            .sheet(isPresented: $showingPairing) {
                if let server = app.activeServer {
                    PairingSheet(
                        target: PairingTarget(
                            name: server.name,
                            baseURL: server.baseURL,
                            endpoints: server.endpoints,
                            existingBookmark: server
                        )
                    )
                }
            }
            .sheet(isPresented: $showingTips) {
                TipJarView()
            }
            .alert(
                activeAlert?.title ?? "",
                isPresented: Binding(
                    get: { activeAlert != nil },
                    set: { if !$0 { activeAlert = nil } }
                ),
                presenting: activeAlert
            ) { alert in
                switch alert {
                case .clearCache:
                    Button("Clear Cache", role: .destructive) {
                        Task { await cache.clear() }
                    }
                    Button("Cancel", role: .cancel) {}
                case .clearHistory:
                    Button("Clear Watch History", role: .destructive) {
                        Task { await clearWatchHistory() }
                    }
                    Button("Cancel", role: .cancel) {}
                case .quality:
                    Button(pendingQualityTitle) {
                        if let pendingQualityRawValue {
                            qualityRawValue = pendingQualityRawValue
                        }
                        pendingQualityRawValue = nil
                    }
                    Button("Cancel", role: .cancel) {
                        pendingQualityRawValue = nil
                    }
                case .historyError:
                    Button("OK", role: .cancel) {}
                }
            } message: { alert in
                Text(alert.message)
            }
        }
    }

    private func clearWatchHistory() async {
        guard let client = app.client else { return }
        clearingHistory = true
        historyCleared = false
        do {
            try await client.clearHistory()
            app.notifyHistoryChanged()
            historyCleared = true
        } catch {
            activeAlert = .historyError("Could not clear history. \(error.localizedDescription)")
        }
        clearingHistory = false
    }
}
#endif
