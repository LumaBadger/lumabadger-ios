#if canImport(UIKit)
import SwiftUI
import OpenVideoCore

public struct SettingsTabView: View {
    @Environment(AppEnvironment.self) private var app
    @AppStorage("streamingQuality") private var qualityRawValue = StreamingQuality.original.rawValue
    @State private var showingPairing = false
    @State private var showingTips = false
    @State private var pairedDevices: PairedDevicesViewModel?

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
                                            Text(device.deviceName)
                                            Text("Last seen \(device.lastSeenAt.formatted(date: .abbreviated, time: .shortened))")
                                                .font(.caption)
                                                .foregroundStyle(.secondary)
                                        }
                                        Spacer()
                                        if pairedDevices.revokingDeviceID == device.id {
                                            ProgressView()
                                        } else {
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
                    LabeledContent("App", value: "OpenVideo")
                    LabeledContent("Version", value: "1.0")
                    LabeledContent("License", value: "Open Source")
                }
            }
            .navigationTitle("Settings")
            .task(id: app.activeServer?.id) {
                guard let client = app.client else {
                    pairedDevices = nil
                    return
                }
                let model = PairedDevicesViewModel(client: client)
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
        }
    }
}
#endif
