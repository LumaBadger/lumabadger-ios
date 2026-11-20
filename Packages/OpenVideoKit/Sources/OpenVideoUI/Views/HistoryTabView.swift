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
    private(set) var operationError: String?
    private(set) var deletingIDs: Set<String> = []
    private(set) var isClearing = false

    var isDeleting: Bool { !deletingIDs.isEmpty }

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

    func delete(entries targets: [HistoryEntry], client: OpenVideoAPIClient) async {
        let ids = Set(targets.map(\.mediaID))
        guard !ids.isEmpty, deletingIDs.isDisjoint(with: ids) else { return }

        operationError = nil
        deletingIDs.formUnion(ids)
        var firstFailure: Error?
        for entry in targets {
            do {
                try await client.deleteHistoryEntry(mediaID: entry.mediaID)
                entries.removeAll { $0.mediaID == entry.mediaID }
            } catch {
                firstFailure = firstFailure ?? error
            }
        }
        deletingIDs.subtract(ids)

        if let firstFailure {
            let remaining = entries.filter { ids.contains($0.mediaID) }.count
            operationError = remaining > 1
                ? "Could not remove \(remaining) history items. \(firstFailure.localizedDescription)"
                : "Could not remove the history item. \(firstFailure.localizedDescription)"
        }
    }

    func clearAll(client: OpenVideoAPIClient) async {
        guard !isClearing else { return }
        operationError = nil
        isClearing = true
        do {
            try await client.clearHistory()
            entries.removeAll()
        } catch {
            operationError = "Could not clear history. \(error.localizedDescription)"
        }
        isClearing = false
    }

    func dismissOperationError() {
        operationError = nil
    }
}

public struct HistoryTabView: View {
    @Environment(AppEnvironment.self) private var app
    @State private var model = HistoryViewModel()
    @State private var playingEntry: HistoryEntry?
    @State private var isSelecting = false
    @State private var selection = Set<String>()
    @State private var showingClearAll = false
    @State private var showingDeleteSelected = false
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
            .toolbar {
                if app.client != nil, !model.entries.isEmpty {
                    ToolbarItem(placement: .topBarLeading) {
                        if isSelecting {
                            Button("Cancel") { endSelection() }
                        } else {
                            Button("Select") { isSelecting = true }
                        }
                    }
                    ToolbarItem(placement: .topBarTrailing) {
                        if isSelecting {
                            Button("Delete", role: .destructive) {
                                showingDeleteSelected = true
                            }
                            .disabled(selection.isEmpty || model.isDeleting)
                        } else {
                            Menu {
                                Button("Clear All History", role: .destructive) {
                                    showingClearAll = true
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                            .disabled(model.isClearing)
                        }
                    }
                }
            }
        }
        .task(id: HistoryReloadKey(serverID: app.activeServer?.id, revision: app.historyRevision)) {
            endSelection()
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
        .confirmationDialog(
            "Delete Selected History?",
            isPresented: $showingDeleteSelected,
            titleVisibility: .visible
        ) {
            Button(
                selection.count == 1 ? "Delete Item" : "Delete \(selection.count) Items",
                role: .destructive
            ) {
                deleteSelected()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Watch progress for the selected items will be removed from the server.")
        }
        .confirmationDialog(
            "Clear All History?",
            isPresented: $showingClearAll,
            titleVisibility: .visible
        ) {
            Button("Clear All History", role: .destructive) {
                clearAll()
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Watch progress for every item will be removed from the server, including across your other paired devices.")
        }
        .alert(
            "Could Not Update History",
            isPresented: Binding(
                get: { model.operationError != nil },
                set: { if !$0 { model.dismissOperationError() } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(model.operationError ?? "")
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
                if isSelecting {
                    selectionRow(for: entry)
                } else {
                    Button {
                        playingEntry = entry
                    } label: {
                        HistoryRow(entry: entry)
                    }
                    .buttonStyle(.plain)
                    .disabled(model.isDeleting || model.isClearing)
                }
            }
            .listStyle(.insetGrouped)
            .refreshable {
                await model.reload(client: client)
            }
        }
    }

    private func selectionRow(for entry: HistoryEntry) -> some View {
        let isSelected = selection.contains(entry.mediaID)
        return Button {
            toggleSelection(entry)
        } label: {
            HStack(spacing: 12) {
                HistoryRow(entry: entry, showsChevron: false)
                Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                    .font(.title3)
                    .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
            }
        }
        .buttonStyle(.plain)
        .disabled(model.isDeleting)
        .accessibilityLabel(isSelected ? "Deselect \(entry.name)" : "Select \(entry.name)")
    }

    private func toggleSelection(_ entry: HistoryEntry) {
        if selection.contains(entry.mediaID) {
            selection.remove(entry.mediaID)
        } else {
            selection.insert(entry.mediaID)
        }
    }

    private func endSelection() {
        isSelecting = false
        selection.removeAll()
    }

    private func deleteSelected() {
        guard let client = app.client else { return }
        let targets = model.entries.filter { selection.contains($0.mediaID) }
        Task {
            await model.delete(entries: targets, client: client)
            endSelection()
        }
    }

    private func clearAll() {
        guard let client = app.client else { return }
        Task {
            await model.clearAll(client: client)
            endSelection()
        }
    }
}

private struct HistoryReloadKey: Equatable {
    let serverID: UUID?
    let revision: Int
}

private struct HistoryRow: View {
    let entry: HistoryEntry
    var showsChevron = true

    init(entry: HistoryEntry, showsChevron: Bool = true) {
        self.entry = entry
        self.showsChevron = showsChevron
    }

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

            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}
#endif
