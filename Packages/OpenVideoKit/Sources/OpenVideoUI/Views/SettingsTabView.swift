#if canImport(UIKit)
import SwiftUI
import OpenVideoCore

public struct SettingsTabView: View {
    @Environment(AppEnvironment.self) private var app
    @AppStorage("streamingQuality") private var qualityRawValue = StreamingQuality.original.rawValue
    @AppStorage(AppEnvironment.deviceNamePreferenceKey) private var deviceName = ""
    @State private var showingPairing = false
    @State private var showingTips = false
    @State private var showingClearCache = false
    @State private var showingClearHistory = false
    @State private var clearingHistory = false
    @State private var historyError: String?
    @State private var historyCleared = false
    @State private var cache = LocalCacheViewModel()
    @State private var pairedDevices: PairedDevicesViewModel?

    public init() {}

    public var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Device Name", text: $deviceName)
                        .textInputAutocapitalization(.words)
                        .autocorrectionDisabled()
                } header: {
                    Text("This Device")
                } footer: {
                    Text("Shared with servers when pairing. Re-pair to update how this device appears in Paired Devices.")
                }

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

                if app.client != nil {
                    Section("Paired Devices") {
                        if let pairedDevices {
                            if pairedDevices.isLoading && pairedDevices.devices.isEmpty {
                                ProgressView()
                            } else if pairedDevices.devices.isEmpty {
                                Text("No paired devices.")
                                    .foregroundStyle(.secondary)
                            } else {
                                ForEach(pairedDevices.devices) { device in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(device.deviceName)
                                                if pairedDevices.isCurrentDevice(device) {
                                                    Text("This Device")
                                                        .font(.caption2.weight(.semibold))
                                                        .foregroundStyle(.tint)
                                                }
                                            }
                                            Text("Last seen \(device.lastSeenAt.formatted(date: .abbreviated, time: .shortened))")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if pairedDevices.revokingDeviceID == device.id {
                                            ProgressView()
                                        } else if !pairedDevices.isCurrentDevice(device) {
                                            Button("Revoke", role: .destructive) {
                                                Task { await pairedDevices.revoke(device) }
                                            }
                                            .buttonStyle(.borderless)
                                        }
                                    }
                                }
                            }
                            if let error = pairedDevices.errorMessage {
                                Text(error)
                                    .font(.footnote)
                                    .foregroundStyle(.red)
                            }
                        } else {
                            ProgressView()
                        }
                    }
                }

                if let info = app.serverInfo {
                    Section("Server Details") {
                        LabeledContent("Name", value: info.name)
                        if let version = info.version {
                            LabeledContent("Version", value: version)
                        }
                        if let pairingRequired = info.pairingRequired {
                            LabeledContent("Pairing Required", value: pairingRequired ? "Yes" : "No")
                        }
                        if let pairingAvailable = info.pairingAvailable {
                            LabeledContent("Pairing Available", value: pairingAvailable ? "Yes" : "No")
                        }
                        if !info.capabilities.isEmpty {
                            LabeledContent("Capabilities", value: info.capabilities.joined(separator: ", "))
                        }
                    }
                }

                Section("Playback") {
                    if app.supports(.qualitySelection) {
                        Picker("Streaming Quality", selection: $qualityRawValue) {
                            ForEach(StreamingQuality.allCases) { quality in
                                Text(quality.title).tag(quality.rawValue)
                            }
                        }
                    } else {
                        LabeledContent("Streaming Quality", value: "Original")
                        Text("This server does not advertise quality selection, so it streams the original file.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    LabeledContent("Cached Thumbnails", value: MediaFormatting.bytes(cache.thumbnailBytes))
                    LabeledContent("Network Cache", value: MediaFormatting.bytes(cache.networkBytes))
                    Button("Clear Cache", role: .destructive) {
                        showingClearCache = true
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
                        showingClearHistory = true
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
                        Text("Watch history cleared.")
                    } else {
                        Text("Removes watch progress from the server for this and all paired devices. Individual items can be removed from the History tab.")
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

                Section("Support") {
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
                    LabeledContent("App", value: OpenVideoUIInfo.appName)
                    LabeledContent("Version", value: OpenVideoUIInfo.versionDisplay)
                    LabeledContent("License", value: "Open Source")
                }
            }
            .navigationTitle("Settings")
            .task {
                if deviceName.isEmpty {
                    deviceName = app.deviceName
                }
                await cache.refresh()
            }
            .task(id: app.activeServer?.id) {
                guard let client = app.client else {
                    pairedDevices = nil
                    return
                }
                let model = PairedDevicesViewModel(
                    client: client,
                    currentDeviceID: app.activeServer?.deviceID
                )
                pairedDevices = model
                await model.load()
            }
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
            .sheet(isPresented: $showingTips) {
                TipJarView()
            }
            .confirmationDialog(
                "Clear Cached Data?",
                isPresented: $showingClearCache,
                titleVisibility: .visible
            ) {
                Button("Clear Cache", role: .destructive) {
                    Task { await cache.clear() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Cached thumbnails and network responses will be removed. Downloads, saved servers, and watch history are kept.")
            }
            .confirmationDialog(
                "Clear Watch History?",
                isPresented: $showingClearHistory,
                titleVisibility: .visible
            ) {
                Button("Clear Watch History", role: .destructive) {
                    Task { await clearWatchHistory() }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Watch progress for every item will be removed from the server, including across your other paired devices.")
            }
            .alert(
                "Could Not Clear History",
                isPresented: Binding(
                    get: { historyError != nil },
                    set: { if !$0 { historyError = nil } }
                )
            ) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(historyError ?? "")
            }
        }
    }

    private func clearWatchHistory() async {
        guard let client = app.client else { return }
        clearingHistory = true
        historyError = nil
        historyCleared = false
        do {
            try await client.clearHistory()
            app.notifyHistoryChanged()
            historyCleared = true
        } catch {
            historyError = "Could not clear history. \(error.localizedDescription)"
        }
        clearingHistory = false
    }
}
#endif
