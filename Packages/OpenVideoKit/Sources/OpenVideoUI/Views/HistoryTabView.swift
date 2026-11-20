#if canImport(UIKit)
import SwiftUI
import Observation
import OpenVideoCore
import OpenVideoNetwork

@MainActor
@Observable
final class HistoryViewModel {
    private(set) var entries: [HistoryEntry] = []
    private(set) var isLoading = false
    private(set) var errorMessage: String?

    func reload(client: OpenVideoAPIClient) async {
        isLoading = true
        errorMessage = nil
        do {
            entries = try await client.history()
        } catch {
            errorMessage = error.localizedDescription
        }
        isLoading = false
    }
}

public struct HistoryTabView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var model = HistoryViewModel()
    @State private var playingEntry: HistoryEntry?
    @AppStorage("streamingQuality") private var qualityRawValue = StreamingQuality.original.rawValue

    public init() {}

    private var quality: StreamingQuality {
        StreamingQuality(rawValue: qualityRawValue) ?? .original
    }

    public var body: some View {
        NavigationStack {
            Group {
                if let client = app.client {
                    content(client: client)
                } else {
                    EmptyStateView(
                        title: "Not Connected",
                        message: "Connect to an OpenVideo server to see your watch history.",
                        systemImage: "wifi.slash"
                    )
                }
            }
            .navigationTitle("History")
        }
        .task(id: app.activeServer?.id) {
            guard let client = app.client else { return }
            await model.reload(client: client)
        }
        .sheet(item: $playingEntry) { entry in
            let localURL = app.downloads?.record(for: entry.mediaID)?.playableLocalURL
            Group {
                if entry.kind == .audio {
                    AudioPlayerView(
                        mediaID: entry.mediaID,
                        title: entry.name,
                        client: app.client,
                        quality: quality.serverValue,
                        localURL: localURL
                    )
                } else {
                    VideoPlayerView(
                        mediaID: entry.mediaID,
                        title: entry.name,
                        client: app.client,
                        quality: quality.serverValue,
                        localURL: localURL
                    )
                }
            }
            .id(entry.mediaID)
        }
    }

    @ViewBuilder
    private func content(client: OpenVideoAPIClient) -> some View {
        if model.entries.isEmpty, model.isLoading {
            ProgressView("Loading history…")
        } else if let errorMessage = model.errorMessage, model.entries.isEmpty {
            ContentUnavailableView {
                Label("Could Not Load History", systemImage: "exclamationmark.triangle.fill")
            } description: {
                Text(errorMessage)
            } actions: {
                Button("Try Again") {
                    Task { await model.reload(client: client) }
                }
            }
        } else if model.entries.isEmpty {
            EmptyStateView(
                title: "No History Yet",
                message: "Videos you watch will appear here with resume progress.",
                systemImage: "clock.arrow.circlepath"
            )
        } else {
            List(model.entries) { entry in
                Button {
                    playingEntry = entry
                } label: {
                    HistoryRow(entry: entry)
                }
                .buttonStyle(.plain)
            }
            .listStyle(.insetGrouped)
            .refreshable {
                await model.reload(client: client)
            }
        }
    }
}

private struct HistoryRow: View {
    let entry: HistoryEntry

    private var lastPlayedText: String {
        "Last played \(entry.updatedAt.formatted(.dateTime.month(.abbreviated).day().hour().minute()))"
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: entry.kind == .audio ? "waveform.circle.fill" : "play.circle.fill")
                .font(.title2)
                .foregroundStyle(.tint)

            VStack(alignment: .leading, spacing: 4) {
                Text(entry.name)
                    .lineLimit(2)
                    .foregroundStyle(.primary)

                if let duration = entry.durationSeconds, duration > 0 {
                    ProgressView(value: entry.progressFraction)
                        .tint(entry.isCompleted ? .green : .accentColor)
                    HStack {
                        Text(entry.isCompleted ? "Watched" : "\(MediaFormatting.duration(entry.positionSeconds)) of \(MediaFormatting.duration(duration))")
                        Spacer()
                        Text(lastPlayedText)
                            .lineLimit(1)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                } else {
                    Text(lastPlayedText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 0)

            Image(systemName: "chevron.right")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}
#endif
