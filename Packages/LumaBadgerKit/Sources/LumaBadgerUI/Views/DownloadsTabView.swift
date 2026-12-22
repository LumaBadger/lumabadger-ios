#if canImport(UIKit)
import SwiftUI
import LumaBadgerCore
import LumaBadgerNetwork
import LumaBadgerStorage

@MainActor
public struct DownloadsTabView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var phase
    @State private var playingItem: OfflineMedia?
    @State private var pendingDelete: OfflineMedia?

    public init() {}

    private var manager: DownloadManager? { app.downloads }

    private var items: [OfflineMedia] { manager?.items ?? [] }

    private var playingVideo: Binding<OfflineMedia?> {
        Binding(
            get: { playingItem?.kind == .video ? playingItem : nil },
            set: { playingItem = $0 }
        )
    }

    private var playingAudio: Binding<OfflineMedia?> {
        Binding(
            get: { playingItem?.kind == .audio ? playingItem : nil },
            set: { playingItem = $0 }
        )
    }

    public var body: some View {
        NavigationStack {
            Group {
                if manager == nil {
                    EmptyStateView(
                        title: "Downloads Unavailable",
                        message: "Local storage could not be opened on this device.",
                        systemImage: "externaldrive.badge.exclamationmark"
                    )
                } else if items.isEmpty {
                    EmptyStateView(
                        title: "No Downloads",
                        message: app.supportsDownloadQualityRenditions
                            ? "Use the download button on a media item to save it at the selected quality. Files above that height are scaled down; smaller files keep their source resolution."
                            : app.supportsDownloadJobs
                            ? "Use the download button on a media item to save it for offline playback. Playable files keep the original, and formats this device cannot play are converted by your server first."
                            : "Use the download button on a media item to save it for offline playback. Downloads keep the server's original file, so formats AVFoundation cannot open are not available offline.",
                        systemImage: "arrow.down.circle"
                    )
                } else {
                    List {
                        Section {
                            storageSummary
                            Text("Resume and watch progress require a connection to the original server. Offline viewing won’t sync later.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        } footer: {
                            Text(
                                app.supportsDownloadQualityRenditions
                                    ? "New video downloads use the selected Conversion Quality. Audio downloads keep their existing format."
                                    : app.supportsDownloadJobs
                                    ? "Playable files keep their original quality. Your server converts media this device cannot play, then downloads the converted file."
                                    : "Downloads keep the server's original file. Formats AVFoundation cannot open require server transcoding and are not available offline."
                            )
                        }

                        Section("Offline Media") {
                            ForEach(items) { item in
                                row(for: item)
                                    .swipeActions(edge: .trailing) {
                                        Button(role: .destructive) {
                                            pendingDelete = item
                                        } label: {
                                            Label("Delete", systemImage: "trash")
                                        }
                                    }
                            }
                        }
                    }
                    .listStyle(.insetGrouped)
                }
            }
            .navigationTitle("Downloads")
            .task(id: phase) {
                guard phase == .active else { return }
                manager?.refresh()
                await manager?.resumePendingJobs()
            }
            .refreshable {
                manager?.refresh()
                await manager?.resumePendingJobs()
            }
        }
        .alert(
            "Delete Download?",
            isPresented: Binding(
                get: { pendingDelete != nil },
                set: { if !$0 { pendingDelete = nil } }
            ),
            presenting: pendingDelete
        ) { item in
            Button("Delete \(item.name)", role: .destructive) {
                manager?.delete(id: item.id)
                pendingDelete = nil
            }
            Button("Cancel", role: .cancel) { pendingDelete = nil }
        } message: { item in
            Text(
                item.isServerJob && manager?.owns(item.id) == true
                    ? "The downloaded file and its server conversion will be removed."
                    : "The downloaded file will be removed from this device."
            )
        }
        .fullScreenCover(item: playingVideo) { item in
            if let url = item.playableLocalURL {
                VideoPlayerView(
                    mediaID: item.mediaID,
                    title: item.name,
                    client: manager?.owns(item.id) == true ? app.client : nil,
                    localURL: url
                )
                .id(item.id)
            }
        }
        .sheet(item: playingAudio) { item in
            if let url = item.playableLocalURL {
                AudioPlayerView(
                    mediaID: item.mediaID,
                    title: item.name,
                    client: manager?.owns(item.id) == true ? app.client : nil,
                    localURL: url
                )
                .id(item.id)
            }
        }
    }

    private var storageSummary: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Offline Storage", systemImage: "internaldrive")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Text(MediaFormatting.bytes(manager?.storageBytes ?? 0))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            ProgressView(
                value: Double(manager?.storageBytes ?? 0),
                total: Double(max((manager?.storageBytes ?? 0) + (manager?.availableBytes ?? 0), 1))
            )
            .tint(.accentColor)

            Text("\(MediaFormatting.bytes(manager?.availableBytes ?? 0)) available on this device")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private func row(for item: OfflineMedia) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Image(systemName: icon(for: item))
                    .font(.title3)
                    .foregroundStyle(.tint)
                    .frame(width: 28)

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.body)
                        .lineLimit(2)

                    Text(item.serverID.flatMap { owner in
                        app.bookmarks.first { $0.serverID == owner }?.name ?? owner
                    } ?? "Local only")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        Text(statusText(for: item))
                        if item.state.canPlay {
                            Text(MediaFormatting.bytes(item.totalBytes))
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                controls(for: item)
            }

            if item.state.isActive {
                ProgressView(value: item.progress)
                    .tint(.accentColor)
            }

            if let message = item.errorMessage,
               item.state == .failed || item.state == .paused {
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(2)
            }
        }
        .padding(.vertical, 4)
    }

    private func icon(for item: OfflineMedia) -> String {
        switch item.state {
        case .completed:
            return item.kind == .audio ? "waveform.circle.fill" : "play.rectangle.fill"
        case .queued, .converting:
            return "arrow.triangle.2.circlepath.circle.fill"
        case .pending:
            return item.isServerJob ? "clock.arrow.circlepath" : "clock.fill"
        case .failed:
            return "exclamationmark.triangle.fill"
        case .paused:
            return "pause.circle.fill"
        case .downloading:
            return "arrow.down.circle.fill"
        }
    }

    private func statusText(for item: OfflineMedia) -> String {
        if item.serverID != nil && item.state != .completed && item.state != .downloading
            && manager?.owns(item.id) != true {
            return "Reconnect to the original server"
        }
        switch item.state {
        case .queued:
            return "Waiting for server…"
        case .converting:
            return "Converting \(Int(item.progress * 100))%"
        case .pending:
            return item.isServerJob ? "Ready to download" : "Waiting…"
        case .downloading:
            return "Downloading \(Int(item.progress * 100))%"
        case .paused:
            return item.isServerJob ? "Conversion paused" : "Paused"
        case .completed:
            return item.supportsOfflinePlayback ? "Downloaded" : "Downloaded · unsupported format"
        case .failed:
            if item.errorCode == "EXPIRED" {
                return "Conversion expired"
            }
            return item.isServerJob ? "Conversion failed" : "Failed"
        }
    }

    @ViewBuilder
    private func controls(for item: OfflineMedia) -> some View {
        switch item.state {
        case .completed:
            if item.playableLocalURL != nil {
                Button {
                    playingItem = item
                } label: {
                    Image(systemName: "play.circle.fill")
                        .font(.title2)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("Play \(item.name) offline")
            }
        case .downloading, .pending:
            Button {
                manager?.pause(id: item.id)
            } label: {
                Image(systemName: "pause.circle")
                    .font(.title2)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Pause download")
        case .queued, .converting:
            Button {
                manager?.pause(id: item.id)
            } label: {
                Image(systemName: "pause.circle")
                    .font(.title2)
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Pause conversion")
        case .paused, .failed:
            Button {
                resume(item)
            } label: {
                Image(systemName: "arrow.clockwise.circle")
                    .font(.title2)
            }
            .buttonStyle(.borderless)
            .disabled(manager?.owns(item.id) != true || (!item.isServerJob && item.requestedQuality == nil && !item.supportsOfflinePlayback))
            .accessibilityLabel(
                item.isServerJob
                    ? "Resume conversion"
                    : item.supportsOfflinePlayback ? "Resume download" : "Format not supported offline"
            )
        }
    }

    private func resume(_ item: OfflineMedia) {
        if item.isServerJob || item.requestedQuality != nil {
            manager?.resumeJob(id: item.id)
            return
        }
        guard manager?.owns(item.id) == true, let client = app.client else { return }
        do {
            let request = try client.downloadRequest(mediaID: item.mediaID)
            manager?.resume(id: item.id, request: request)
        } catch {
            manager?.lastError = error.localizedDescription
        }
    }
}
#endif
