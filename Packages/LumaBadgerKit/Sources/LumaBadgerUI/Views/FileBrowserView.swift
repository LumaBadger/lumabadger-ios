#if canImport(UIKit)
import SwiftUI
import LumaBadgerCore
import LumaBadgerNetwork

public struct FileBrowserView: View {
    @Environment(AppEnvironment.self) private var app
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: BrowseViewModel
    @State private var playingItem: MediaItem?
    @State private var viewingImage: MediaItem?
    @State private var downloadError: String?
    @State private var checkingDownloads: Set<String> = []
    @State private var unverifiedOriginal: (item: MediaItem, owner: String)?
    @AppStorage("streamingQuality") private var qualityRawValue = StreamingQuality.original.rawValue
    @AppStorage(DownloadQuality.conversionQualityDefaultsKey) private var conversionQualityRawValue = DownloadQuality.original.rawValue

    private let client: LumaBadgerAPIClient

    public init(client: LumaBadgerAPIClient, path: String) {
        self.client = client
        _model = State(initialValue: BrowseViewModel(client: client, path: path))
    }

    init(client: LumaBadgerAPIClient, location: BrowseLocation) {
        self.client = client
        _model = State(initialValue: BrowseViewModel(client: client, location: location))
    }

    private var quality: StreamingQuality {
        StreamingQuality(rawValue: qualityRawValue) ?? .original
    }

    private var requestedQuality: String? {
        app.supportsExplicitStreamingQuality ? quality.serverValue : nil
    }

    private var playingVideo: Binding<MediaItem?> {
        Binding(
            get: { playingItem?.kind == .video ? playingItem : nil },
            set: { playingItem = $0 }
        )
    }

    private var playingAudio: Binding<MediaItem?> {
        Binding(
            get: { playingItem?.kind == .audio ? playingItem : nil },
            set: { playingItem = $0 }
        )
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
                        NavigationLink(value: model.childLocation(for: folder)) {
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

            if !model.images.isEmpty {
                Section("Images") {
                    ForEach(model.images) { item in
                        Button {
                            viewingImage = item
                        } label: {
                            HStack(spacing: 12) {
                                MediaThumbnailView(item: item, client: client)
                                Text(item.name)
                                    .lineLimit(2)
                                    .foregroundStyle(.primary)
                                Spacer(minLength: 0)
                                Image(systemName: "photo")
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }

            if model.nextOffset != nil {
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
                    .task(id: model.nextOffset) {
                        guard model.nextOffset != nil, !model.isLoading else { return }
                        await model.loadMore()
                    }
                }
            }

            if let errorMessage = model.errorMessage, model.listing != nil {
                Section {
                    Label("Could not refresh: \(errorMessage)", systemImage: "wifi.exclamationmark")
                        .foregroundStyle(.orange)
                }
            }

            Section {
            } footer: {
                Text(
                    model.isLoading && model.listing != nil
                        ? "Showing the current listing while the server refreshes…"
                        : "The last loaded listing stays visible while the server refreshes. Pull to refresh for new files."
                )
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
        .onAppear {
            guard model.hasLoaded else { return }
            Task { await model.refresh() }
        }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, model.hasLoaded else { return }
            Task { await model.refresh() }
        }
        .onChange(of: app.historyRevision) { _, _ in
            Task { await model.refreshHistory() }
        }
        .overlay(alignment: .bottom) {
            if model.isLoading && model.listing != nil {
                ProgressView()
                    .padding(8)
                    .background(.regularMaterial, in: Capsule())
                    .padding(.bottom, 8)
            }
        }
        .fullScreenCover(item: playingVideo, onDismiss: {
            Task { await model.refresh() }
        }) { item in
            VideoPlayerView(
                mediaID: item.id,
                title: item.name,
                client: client,
                quality: requestedQuality,
                localURL: app.downloads?.record(for: item.id)?.playableLocalURL,
                staleMediaResolver: { await model.resolveFreshID(for: item) }
            )
            .id(item.id)
        }
        .sheet(item: playingAudio, onDismiss: {
            Task { await model.refresh() }
        }) { item in
            AudioPlayerView(
                mediaID: item.id,
                title: item.name,
                client: client,
                quality: requestedQuality,
                localURL: app.downloads?.record(for: item.id)?.playableLocalURL,
                staleMediaResolver: { await model.resolveFreshID(for: item) }
            )
            .id(item.id)
        }
        .fullScreenCover(item: $viewingImage) { item in
            ImageViewerView(items: model.images, startItem: item, client: client)
                .id(item.id)
        }
        .alert(
            "Download an unverified original?",
            isPresented: Binding(
                get: { unverifiedOriginal != nil },
                set: { if !$0 { unverifiedOriginal = nil } }
            ),
            presenting: unverifiedOriginal
        ) { pending in
            Button("Download Original") {
                guard app.downloads?.serverID == pending.owner else { return }
                startDownload(pending.item)
            }
            Button("Cancel", role: .cancel) {}
        } message: { pending in
            Text("The server couldn’t verify the codecs or convert this file. \(pending.item.name) may not play offline.")
        }
        .alert(
            "Download Unavailable",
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
        let record = app.downloads?.record(for: item.id)
        let checking = checkingDownloads.contains(item.id)
        let downloaded = record?.state == .completed
        let converting = record?.state.isConverting == true
        let downloading = record?.state == .downloading
        let failedConversion = record?.jobID != nil && record?.state == .failed
        let pausedConversion = record?.jobID != nil && record?.state == .paused
        let pendingConversion = record?.jobID != nil && record?.state == .pending
        let supported = item.supportsOfflinePlayback
        let plan = OfflineDownloadPlan(
            item: item,
            requestedQuality: conversionQuality,
            supportsDownloadJobs: app.supportsDownloadJobs,
            supportsQualityRenditions: app.supportsDownloadQualityRenditions
        )
        let canConvert = plan.action == .convert
        let renditionTitle = plan.quality == .original ? nil : "Download \(plan.quality.title)"

        Button {
            if downloaded || downloading { return }
            if converting {
                downloadError = "\(item.name) is already being converted."
            } else if canConvert || record?.jobID != nil {
                startConversion(item, quality: plan.quality)
            } else if supported {
                checkOriginal(item)
            } else {
                downloadError = "\(item.name) cannot be played offline right now. "
                    + "The server cannot convert it for offline playback, either because conversion is temporarily unavailable or because this file is not supported."
            }
        } label: {
            Label(
                checking ? "Checking…" : downloaded
                    ? "Downloaded"
                    : converting
                        ? "Converting…"
                        : downloading
                            ? "Downloading…"
                            : failedConversion
                                ? "Retry Conversion"
                                : pausedConversion
                                    ? "Resume Conversion"
                                    : pendingConversion
                                        ? "Download Converted"
                                        : canConvert
                                            ? renditionTitle ?? "Convert & Download"
                                            : supported ? "Download" : "Not Available Offline",
                systemImage: downloaded
                    ? "checkmark.circle"
                    : converting
                        ? "arrow.triangle.2.circlepath"
                        : downloading
                            ? "arrow.down.circle"
                            : failedConversion
                                ? "arrow.clockwise.circle"
                                : pausedConversion
                                    ? "play.circle"
                                    : pendingConversion
                                        ? "arrow.down.circle"
                                        : canConvert
                                            ? "arrow.triangle.2.circlepath"
                                            : supported ? "arrow.down.circle" : "xmark.circle"
            )
        }
        .tint(downloaded ? .green : (supported || canConvert ? .blue : .orange))
        .disabled(checking || downloaded || converting || downloading)
    }

    private var conversionQuality: DownloadQuality {
        DownloadQuality(rawValue: conversionQualityRawValue) ?? .original
    }

    private func startConversion(_ item: MediaItem, quality: DownloadQuality) {
        guard let manager = app.downloads else {
            downloadError = "Offline storage is unavailable on this device."
            return
        }
        let owner = manager.serverID
        Task {
            guard manager.serverID == owner else { return }
            if let record = manager.record(for: item.id),
               record.serverStatus == DownloadJobStatus.ready.rawValue {
                await manager.retryConversion(id: record.id, quality: quality)
            } else {
                await manager.startConversion(item: item, quality: quality)
            }
            if let message = manager.lastError {
                downloadError = message
                manager.lastError = nil
            }
        }
    }

    private func checkOriginal(_ item: MediaItem) {
        guard let owner = app.downloads?.serverID, app.client?.configuration == client.configuration else {
            downloadError = "Reconnect to your server before downloading."
            return
        }
        guard checkingDownloads.insert(item.id).inserted else { return }
        Task {
            defer { checkingDownloads.remove(item.id) }
            let details: MediaDetails?
            do {
                details = try await client.mediaDetails(mediaID: item.id)
            } catch let error as APIError where error.isUnauthorized || error.isForbidden || error.isNotFound {
                downloadError = error.localizedDescription
                return
            } catch {
                details = nil
            }
            guard app.downloads?.serverID == owner, !Task.isCancelled else { return }
            switch OriginalDownloadDecision.resolve(
                details: details, kind: item.kind, canConvert: app.supportsDownloadJobs
            ) {
            case .direct:
                startDownload(item)
            case .convert:
                startConversion(item, quality: .original)
            case .confirmUnverified:
                unverifiedOriginal = (item, owner)
            case .unavailable:
                downloadError = "This file needs conversion for offline playback. Conversion is currently unavailable on this server."
            }
        }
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
                MediaThumbnailView(
                    item: item,
                    client: client
                )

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
                        if item.kind == .video, model.hasHistoryData, model.historyEntry(for: item) == nil {
                            Text("Unplayed")
                                .font(.caption2.weight(.semibold))
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(Color.secondary.opacity(0.15), in: Capsule())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    if let progress = watchProgress(for: item) {
                        ProgressView(value: progress)
                            .tint(.accentColor)
                            .scaleEffect(x: 1, y: 0.6)
                    }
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

    private func watchProgress(for item: MediaItem) -> Double? {
        guard item.kind == .video,
              let entry = model.historyEntry(for: item),
              !entry.isCompleted else { return nil }
        let fraction = entry.progressFraction
        return fraction > 0 ? fraction : nil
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
