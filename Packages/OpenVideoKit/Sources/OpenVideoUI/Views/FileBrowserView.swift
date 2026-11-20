#if canImport(UIKit)
import SwiftUI
import OpenVideoCore
import OpenVideoNetwork

public struct FileBrowserView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var model: BrowseViewModel
    @State private var playingItem: MediaItem?
    @State private var downloadError: String?
    @AppStorage("streamingQuality") private var qualityRawValue = StreamingQuality.original.rawValue

    private let client: OpenVideoAPIClient

    public init(client: OpenVideoAPIClient, path: String) {
        self.client = client
        _model = State(initialValue: BrowseViewModel(client: client, path: path))
    }

    init(client: OpenVideoAPIClient, location: BrowseLocation) {
        self.client = client
        _model = State(initialValue: BrowseViewModel(client: client, location: location))
    }

    private var quality: StreamingQuality {
        StreamingQuality(rawValue: qualityRawValue) ?? .original
    }

    public var body: some View {
        List {
            if model.isLoading && model.listing == nil {
                Section {
                    HStack {
                        Spacer()
                        ProgressView("Loading…")
                        Spacer()
                    }
                }
            }

            if let errorMessage = model.errorMessage, model.listing == nil {
                Section {
                    Label(errorMessage, systemImage: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Button("Try Again") {
                        Task { await model.refresh() }
                    }
                }
            }

            if model.isEmpty {
                Section {
                    ContentUnavailableView(
                        "Empty Folder",
                        systemImage: "folder",
                        description: Text("There is nothing to play in this folder.")
                    )
                }
            }

            if !model.folders.isEmpty {
                Section("Folders") {
                    ForEach(model.folders) { folder in
                        NavigationLink {
                            FileBrowserView(client: client, location: model.childLocation(for: folder))
                        } label: {
                            Label(folder.name, systemImage: "folder.fill")
                                .labelStyle(.titleAndIcon)
                        }
                    }
                }
            }

            if !model.videos.isEmpty {
                Section("Videos") {
                    ForEach(model.videos) { item in
                        mediaRow(item)
                            .swipeActions(edge: .trailing) {
                                downloadAction(for: item)
                            }
                    }
                }
            }

            if !model.audio.isEmpty {
                Section("Audio") {
                    ForEach(model.audio) { item in
                        mediaRow(item)
                            .swipeActions(edge: .trailing) {
                                downloadAction(for: item)
                            }
                    }
                }
            }

            if model.nextCursor != nil {
                Section {
                    Button {
                        Task { await model.loadMore() }
                    } label: {
                        HStack {
                            Spacer()
                            if model.isLoading {
                                ProgressView()
                            } else {
                                Text("Load More")
                            }
                            Spacer()
                        }
                    }
                    .disabled(model.isLoading)
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(model.title)
        .refreshable {
            await model.refresh()
        }
        .task {
            await model.load()
        }
        .overlay(alignment: .bottom) {
            if model.isLoading && model.listing != nil {
                ProgressView()
                    .padding(8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 8)
            }
        }
        .sheet(item: $playingItem) { item in
            let localURL = app.downloads?.record(for: item.id)?.playableLocalURL
            Group {
                if item.kind == .audio {
                    AudioPlayerView(
                        mediaID: item.id,
                        title: item.name,
                        client: client,
                        quality: quality.serverValue,
                        localURL: localURL
                    )
                } else {
                    VideoPlayerView(
                        mediaID: item.id,
                        title: item.name,
                        client: client,
                        quality: quality.serverValue,
                        localURL: localURL
                    )
                }
            }
            .id(item.id)
        }
        .alert(
            "Download Failed",
            isPresented: Binding(
                get: { downloadError != nil },
                set: { if !$0 { downloadError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { downloadError = nil }
        } message: {
            Text(downloadError ?? "")
        }
    }

    @ViewBuilder
    private func downloadAction(for item: MediaItem) -> some View {
        let downloaded = app.downloads?.record(for: item.id)?.state == .completed
        Button {
            startDownload(item)
        } label: {
            Label(
                downloaded ? "Downloaded" : "Download",
                systemImage: downloaded ? "checkmark.circle" : "arrow.down.circle"
            )
        }
        .tint(.blue)
        .disabled(downloaded || !item.isPlayable)
    }

    private func startDownload(_ item: MediaItem) {
        guard let manager = app.downloads else {
            downloadError = "Offline storage is unavailable on this device."
            return
        }
        if let existing = manager.record(for: item.id) {
            downloadError = existing.state == .completed
                ? "\(item.name) is already downloaded."
                : "\(item.name) is already queued for download."
            return
        }
        guard let client = app.client else {
            downloadError = "Connect to your server before downloading media."
            return
        }
        do {
            let request = try client.downloadRequest(mediaID: item.id)
            manager.enqueue(request, item: item)
        } catch {
            downloadError = error.localizedDescription
        }
    }

    private func mediaRow(_ item: MediaItem) -> some View {
        Button {
            if item.isPlayable {
                playingItem = item
            }
        } label: {
            HStack(spacing: 12) {
                MediaThumbnailView(item: item, client: client)

                VStack(alignment: .leading, spacing: 3) {
                    Text(item.name)
                        .font(.body)
                        .lineLimit(2)
                        .foregroundStyle(.primary)

                    HStack(spacing: 8) {
                        if let duration = item.durationSeconds {
                            Label(MediaFormatting.duration(duration), systemImage: "clock")
                        }
                        if let size = item.sizeBytes {
                            Text(MediaFormatting.bytes(size))
                        }
                        if let resolution = resolutionLabel(item) {
                            Text(resolution)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }

                Spacer(minLength: 0)

                Image(systemName: item.kind == .audio ? "waveform" : "play.circle")
                    .font(.title2)
                    .foregroundStyle(.secondary)
            }
            .padding(.vertical, 2)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!item.isPlayable)
        .accessibilityHint(item.isPlayable ? "Plays \(item.name)" : "")
    }

    private func resolutionLabel(_ item: MediaItem) -> String? {
        guard let width = item.width, let height = item.height else { return nil }
        let short = min(width, height)
        guard short >= 720 else { return "\(width)×\(height)" }
        let label = short >= 2160 ? "4K" : (short >= 1080 ? "1080p" : "720p")
        return item.rotationDegrees.map { _ in "\(label) · rotated" } ?? label
    }
}
#endif
