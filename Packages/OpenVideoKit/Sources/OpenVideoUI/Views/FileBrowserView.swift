#if canImport(UIKit)
import SwiftUI
import OpenVideoCore
import OpenVideoNetwork

public struct FileBrowserView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var model: BrowseViewModel

    private let client: OpenVideoAPIClient

    public init(client: OpenVideoAPIClient, path: String) {
        self.client = client
        _model = State(initialValue: BrowseViewModel(client: client, path: path))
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
                        NavigationLink(value: folder) {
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
                    }
                }
            }

            if !model.audio.isEmpty {
                Section("Audio") {
                    ForEach(model.audio) { item in
                        mediaRow(item)
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle(model.title)
        .navigationDestination(for: MediaItem.self) { folder in
            FileBrowserView(client: client, path: folder.path)
        }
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
    }

    private func mediaRow(_ item: MediaItem) -> some View {
        HStack(spacing: 12) {
            MediaThumbnailView(item: item, client: client)

            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.body)
                    .lineLimit(2)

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
        .accessibilityElement(children: .combine)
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
