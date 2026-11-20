import Foundation
import Observation
import OpenVideoCore

/// Owns the background URLSession used for offline media and mirrors the
/// persisted registry into observable state for the Downloads tab.
@MainActor
@Observable
public final class DownloadManager: NSObject, URLSessionDownloadDelegate {
    public private(set) var items: [OfflineMedia] = []
    public private(set) var storageBytes: Int64 = 0
    public private(set) var availableBytes: Int64 = 0
    public var lastError: String?

    private let repository: OfflineMediaRepository
    private var session: URLSession!
    private var persistedProgress: [String: Int64] = [:]

    public init(database: AppDatabase) {
        repository = OfflineMediaRepository(database: database)
        super.init()

        let configuration = URLSessionConfiguration.background(withIdentifier: "org.openvideo.downloads")
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        configuration.httpMaximumConnectionsPerHost = 2
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        refresh()
        Task { await reconcileOrphanedDownloads() }
    }

    /// Background tasks do not survive a reinstall, and the system may drop
    /// them while the app is terminated. Anything still marked active without
    /// a live task becomes paused so the user can resume it deliberately.
    public func reconcileOrphanedDownloads(activeTaskIDs: Set<String>? = nil) async {
        let ids: Set<String>
        if let activeTaskIDs {
            ids = activeTaskIDs
        } else {
            ids = await withCheckedContinuation { continuation in
                session.getAllTasks { tasks in
                    continuation.resume(
                        returning: Set(tasks.compactMap(\.taskDescription))
                    )
                }
            }
        }
        refresh()
        for item in items where item.state.isActive && !ids.contains(item.id) {
            try? repository.updateState(id: item.id, state: .paused)
        }
        refresh()
    }

    // MARK: - Registry

    public func refresh() {
        do {
            items = try repository.all()
            recomputeStorage()
        } catch {
            lastError = error.localizedDescription
        }
    }

    public func record(for id: String) -> OfflineMedia? {
        items.first { $0.id == id }
    }

    public func enqueue(_ request: URLRequest, item: MediaItem) {
        do {
            try repository.save(
                OfflineMedia(
                    id: item.id,
                    name: item.name,
                    kind: item.kind,
                    state: .downloading,
                    totalBytes: item.sizeBytes ?? 0,
                    durationSeconds: item.durationSeconds
                )
            )
        } catch {
            lastError = "Could not queue download: \(error.localizedDescription)"
            return
        }

        let task = session.downloadTask(with: request)
        task.taskDescription = item.id
        task.resume()
        refresh()
    }

    public func pause(id: String) {
        cancelTasks(for: id, savingResumeData: true)
        do {
            try repository.updateState(id: id, state: .paused)
        } catch {
            lastError = error.localizedDescription
        }
        refresh()
    }

    public func resume(id: String, request: URLRequest) {
        let resumeData = (try? repository.find(id: id))?.resumeData
        do {
            try repository.updateState(id: id, state: .downloading)
        } catch {
            lastError = error.localizedDescription
            return
        }
        let task: URLSessionDownloadTask
        if let resumeData, !resumeData.isEmpty {
            task = session.downloadTask(withResumeData: resumeData)
        } else {
            task = session.downloadTask(with: request)
        }
        task.taskDescription = id
        task.resume()
        try? repository.clearResumeData(id: id)
        refresh()
    }

    public func delete(id: String) {
        cancelTasks(for: id, savingResumeData: false)
        if let record = try? repository.find(id: id), let path = record.localPath {
            try? FileManager.default.removeItem(atPath: path)
        }
        do {
            try repository.delete(id: id)
            refresh()
        } catch {
            lastError = error.localizedDescription
        }
    }

    private func cancelTasks(for id: String, savingResumeData: Bool) {
        session.getAllTasks { [weak self] tasks in
            guard let self else { return }
            for case let task as URLSessionDownloadTask in tasks where task.taskDescription == id {
                if savingResumeData {
                    task.cancel { data in
                        guard let data else { return }
                        Task { @MainActor in
                            self.storeResumeData(id: id, data: data)
                        }
                    }
                } else {
                    task.cancel()
                }
            }
        }
    }

    private func storeResumeData(id: String, data: Data) {
        try? repository.saveResumeData(id: id, data: data)
        refresh()
    }

    private func recomputeStorage() {
        storageBytes = items.filter(\.state.canPlay).reduce(0) { $0 + $1.totalBytes }
        if let directory = try? OfflineStorage.downloadsDirectory(),
           let values = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]) {
            availableBytes = Int64(values.volumeAvailableCapacityForImportantUsage ?? 0)
        }
    }

    // MARK: - Delegate

    nonisolated public func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let id = downloadTask.taskDescription else { return }
        Task { @MainActor [weak self] in
            self?.applyProgress(id: id, written: totalBytesWritten, expected: totalBytesExpectedToWrite)
        }
    }

    private func applyProgress(id: String, written: Int64, expected: Int64) {
        if let index = items.firstIndex(where: { $0.id == id }) {
            items[index].downloadedBytes = written
            if expected > 0 {
                items[index].totalBytes = expected
            }
            items[index].state = .downloading
        }
        let marker = persistedProgress[id] ?? 0
        if written - marker >= 1_000_000 || expected == written {
            persistedProgress[id] = written
            try? repository.updateProgress(id: id, downloadedBytes: written, totalBytes: expected)
        }
    }

    nonisolated public func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let id = downloadTask.taskDescription else { return }
        do {
            let existing = try repository.find(id: id)
            let displayName = existing?.name ?? downloadTask.response?.suggestedFilename ?? "media"
            let destination = try OfflineStorage.destination(for: id, name: displayName)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: location, to: destination)
            OfflineStorage.excludeFromBackup(destination)
            let attributes = try FileManager.default.attributesOfItem(atPath: destination.path)
            let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            try repository.markCompleted(id: id, localPath: destination.path, totalBytes: size)
        } catch {
            try? repository.markFailed(id: id, message: error.localizedDescription)
        }
        Task { @MainActor [weak self] in
            self?.refresh()
        }
    }

    nonisolated public func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        BackgroundSessionEvents.shared.complete()
    }

    nonisolated public func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didCompleteWithError error: Error?
    ) {
        guard let error, let id = task.taskDescription else { return }
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
            return
        }
        if let data = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data {
            try? repository.saveResumeData(id: id, data: data)
        }
        try? repository.markFailed(id: id, message: error.localizedDescription)
        Task { @MainActor [weak self] in
            self?.refresh()
        }
    }
}
