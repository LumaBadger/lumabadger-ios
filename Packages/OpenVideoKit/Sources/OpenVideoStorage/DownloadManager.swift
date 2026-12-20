import Foundation
import Observation
import OpenVideoCore
import OpenVideoNetwork

/// Owns the background URLSession used for offline media and mirrors the
/// persisted registry into observable state for the Downloads tab. It also
/// drives server-side conversion jobs: creating them, polling their status,
/// downloading the resulting artifact, acknowledging it, and canceling it.
@MainActor
@Observable
public final class DownloadManager: NSObject, URLSessionDownloadDelegate {
    public static let wifiOnlyDownloadsDefaultsKey = "wifiOnlyDownloads"

    public private(set) var items: [OfflineMedia] = []
    public private(set) var storageBytes: Int64 = 0
    public private(set) var availableBytes: Int64 = 0
    public private(set) var allowsCellularDownloads: Bool
    public var lastError: String?

    /// Called when the server reports that offline conversion is no longer
    /// operational. The advertised download capabilities are stale at that
    /// point, so the owner refreshes them.
    public var onConversionReadinessLost: (@MainActor @Sendable () -> Void)?

    /// Supplies the free space available for downloads. The default reads the
    /// capacity of the volume that holds the offline downloads.
    public var availableCapacityProvider: (@MainActor () -> Int64?)?

    private let repository: OfflineMediaRepository
    private var session: URLSession!
    private var persistedProgress: [String: Int64] = [:]
    public private(set) var serverID: String?
    private var client: OpenVideoAPIClient?
    private var pollingTasks: [String: Task<Void, Never>] = [:]

    public init(database: AppDatabase) {
        repository = OfflineMediaRepository(database: database)
        allowsCellularDownloads = !UserDefaults.standard.bool(forKey: Self.wifiOnlyDownloadsDefaultsKey)
        super.init()

        let configuration = URLSessionConfiguration.background(withIdentifier: "org.openvideo.downloads")
        configuration.sessionSendsLaunchEvents = true
        configuration.isDiscretionary = false
        configuration.httpMaximumConnectionsPerHost = 2
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        refresh()
        Task { await reconcileOrphanedDownloads() }
    }

    /// Applies the Wi-Fi Only setting to newly created tasks. Tasks that are
    /// already running keep the policy they started with.
    public func setAllowsCellularDownloads(_ allowed: Bool) {
        allowsCellularDownloads = allowed
        UserDefaults.standard.set(!allowed, forKey: Self.wifiOnlyDownloadsDefaultsKey)
    }

    // MARK: - Client wiring

    /// Attaches the active server client. Conversion polling only runs while a
    /// client is available; records stay intact across disconnects.
    public func updateClient(_ client: OpenVideoAPIClient?, serverID: String?) {
        for task in pollingTasks.values { task.cancel() }
        pollingTasks.removeAll()
        self.serverID = client == nil ? nil : serverID
        self.client = serverID?.isEmpty == false ? client : nil
        if self.client != nil {
            Task { await resumePendingJobs() }
        }
    }

    public func owns(_ id: String) -> Bool {
        guard let serverID, client != nil else { return false }
        return OfflineMedia.owner(of: id) == serverID
    }

    /// Background tasks do not survive a reinstall, and the system may drop
    /// them while the app is terminated. Anything still marked active without
    /// a live task becomes paused so the user can resume it deliberately, and
    /// completed records whose local file disappeared become failed.
    /// Conversion jobs that are still queued or converting have no URLSession
    /// task by design, so only artifact transfers are reconciled.
    public func reconcileOrphanedDownloads(activeTaskIDs: Set<String>? = nil) async {
        let ids: Set<String>
        if let activeTaskIDs {
            ids = activeTaskIDs
        } else {
            ids = await currentTaskIDs()
        }
        refresh()
        for item in items {
            if item.state.canPlay {
                guard let path = item.localPath,
                      FileManager.default.fileExists(atPath: path) else {
                    try? repository.markFailed(
                        id: item.id,
                        message: "The downloaded file is missing from this device. Download it again.",
                        code: "FILE_MISSING"
                    )
                    continue
                }
                continue
            }
            guard item.state.isActive, !ids.contains(item.id) else { continue }
            if item.jobID != nil && item.serverStatus != DownloadJobStatus.ready.rawValue {
                continue
            }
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
        guard let serverID else { return nil }
        let key = OfflineMedia.storageID(serverID: serverID, mediaID: id)
        return items.first { $0.id == key }
    }

    // MARK: - Direct downloads

    public func enqueue(_ request: URLRequest, item: MediaItem) {
        guard let serverID, let client, request.url == (try? client.downloadRequest(mediaID: item.id).url) else {
            lastError = "Reconnect to verify the download server."
            return
        }
        let id = OfflineMedia.storageID(serverID: serverID, mediaID: item.id)
        guard ensureFreeSpace(
            expectedBytes: item.sizeBytes,
            alreadyDownloaded: 0,
            id: id
        ) else {
            return
        }

        var request = request
        request.allowsCellularAccess = allowsCellularDownloads
        pollingTasks[id]?.cancel()
        pollingTasks[id] = nil
        do {
            try repository.save(
                OfflineMedia(
                    id: id,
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
        task.taskDescription = id
        task.resume()
        refresh()
    }

    // MARK: - Conversion jobs

    /// Starts a server-side download job for a conversion or an explicit
    /// rendition of an otherwise playable file.
    public func startConversion(item: MediaItem, quality: DownloadQuality? = nil) async {
        guard let client, let serverID else {
            lastError = "Connect to your server before converting media."
            return
        }

        let id = OfflineMedia.storageID(serverID: serverID, mediaID: item.id)
        if let existing = try? repository.find(id: id) {
            if existing.state == .completed || existing.state.isActive {
                refresh()
                return
            }
            if existing.state == .paused, existing.jobID != nil {
                resumeJob(id: id)
                return
            }
            if let jobID = existing.jobID,
               existing.serverStatus == DownloadJobStatus.ready.rawValue,
               existing.errorCode != "EXPIRED",
               existing.errorCode != "FILE_MISSING" {
                do {
                    try startArtifactDownload(id: id, jobID: jobID, resumeData: existing.resumeData)
                } catch {
                    lastError = error.localizedDescription
                }
                return
            }
            if let jobID = existing.jobID {
                try? await client.cancelDownloadJob(id: jobID)
            }
        }

        guard owns(id) else { return }
        guard ensureFreeSpace(
            expectedBytes: nil,
            alreadyDownloaded: 0,
            id: id
        ) else {
            return
        }

        do {
            try repository.save(
                OfflineMedia(
                    id: id,
                    name: item.name,
                    kind: item.kind,
                    state: .queued,
                    totalBytes: 0,
                    durationSeconds: item.durationSeconds,
                    jobProgress: 0,
                    requestedQuality: quality ?? .original
                )
            )
            refresh()

            let job = try await client.createDownloadJob(mediaID: item.id, quality: quality)
            try repository.updateJob(id: id, job: job)
            refresh()

            if job.status == .ready {
                try startArtifactDownload(id: id, jobID: job.id)
            } else {
                beginPolling(id: id)
            }
        } catch {
            let message = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
            try? repository.markFailed(
                id: id,
                message: message,
                code: (error as? DownloadJobError)?.code
            )
            refresh()
            lastError = message
            if owns(id), (error as? DownloadJobError)?.isConversionReadinessLost == true {
                onConversionReadinessLost?()
            }
        }
    }

    /// Retries a failed conversion, reusing a still-ready artifact when the
    /// failure happened during the download rather than during conversion.
    /// Pass `quality` to use a newly selected setting; otherwise the quality
    /// recorded with the original job is reused.
    public func retryConversion(id: String, quality: DownloadQuality? = nil) async {
        guard owns(id) else { return }
        guard let record = try? repository.find(id: id) else { return }

        if record.serverStatus == DownloadJobStatus.ready.rawValue,
           record.errorCode != "EXPIRED",
           record.errorCode != "FILE_MISSING",
           let jobID = record.jobID {
            do {
                try startArtifactDownload(id: id, jobID: jobID, resumeData: record.resumeData)
                return
            } catch {
                lastError = error.localizedDescription
            }
        }

        if let jobID = record.jobID, let client {
            try? await client.cancelDownloadJob(id: jobID)
        }

        guard owns(id) else { return }
        let item = MediaItem(
            id: record.mediaID,
            name: record.name,
            path: "",
            kind: record.kind,
            sizeBytes: record.totalBytes > 0 ? record.totalBytes : nil,
            durationSeconds: record.durationSeconds
        )
        await startConversion(item: item, quality: quality ?? record.requestedQuality)
    }

    /// Resumes a paused conversion or its artifact download.
    public func resumeJob(id: String) {
        guard owns(id) else { return }
        guard let record = try? repository.find(id: id) else { return }
        if record.state == .failed {
            Task { await retryConversion(id: id) }
            return
        }
        if record.errorCode == "EXPIRED" {
            Task { await retryConversion(id: id) }
            return
        }
        if record.serverStatus == DownloadJobStatus.ready.rawValue, let jobID = record.jobID {
            do {
                try startArtifactDownload(id: id, jobID: jobID, resumeData: record.resumeData)
            } catch {
                lastError = error.localizedDescription
            }
            return
        }
        let resumedState: DownloadState = record.serverStatus == DownloadJobStatus.queued.rawValue
            ? .queued
            : .converting
        try? repository.updateState(id: id, state: resumedState)
        beginPolling(id: id)
        refresh()
    }

    /// Resumes polling for every job that should still be making progress.
    public func resumePendingJobs() async {
        guard client != nil else { return }
        refresh()
        let active = await currentTaskIDs()

        for item in items where owns(item.id) && item.jobID != nil {
            switch item.state {
            case .queued, .converting, .pending:
                beginPolling(id: item.id)
            case .downloading:
                if !active.contains(item.id), let jobID = item.jobID {
                    try? startArtifactDownload(id: item.id, jobID: jobID)
                }
            case .paused:
                if item.serverStatus == DownloadJobStatus.ready.rawValue,
                   item.errorCode != "EXPIRED",
                   item.resumeData == nil,
                   let jobID = item.jobID {
                    try? startArtifactDownload(id: item.id, jobID: jobID)
                }
            case .completed:
                if !item.acknowledged {
                    await acknowledgeIfNeeded(id: item.id)
                }
            case .failed:
                break
            }
        }
    }

    // MARK: - Pause, resume, delete

    public func pause(id: String) {
        if let record = try? repository.find(id: id), record.jobID != nil {
            pollingTasks[id]?.cancel()
            pollingTasks[id] = nil
            if record.state == .downloading || record.serverStatus == DownloadJobStatus.ready.rawValue {
                cancelTasks(for: id, savingResumeData: true)
            }
            try? repository.updateState(id: id, state: .paused)
            refresh()
            return
        }

        cancelTasks(for: id, savingResumeData: true)
        do {
            try repository.updateState(id: id, state: .paused)
        } catch {
            lastError = error.localizedDescription
        }
        refresh()
    }

    public func resume(id: String, request: URLRequest) {
        guard owns(id), let client, let item = try? repository.find(id: id),
              request.url == (try? client.downloadRequest(mediaID: item.mediaID).url) else { return }
        if let record = try? repository.find(id: id), record.jobID != nil {
            resumeJob(id: id)
            return
        }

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
            var request = request
            request.allowsCellularAccess = allowsCellularDownloads
            task = session.downloadTask(with: request)
        }
        task.taskDescription = id
        task.resume()
        try? repository.clearResumeData(id: id)
        refresh()
    }

    public func delete(id: String) {
        pollingTasks[id]?.cancel()
        pollingTasks[id] = nil

        let record = try? repository.find(id: id)
        if owns(id), let jobID = record?.jobID, record?.acknowledged == false, let client {
            Task {
                try? await client.cancelDownloadJob(id: jobID)
            }
        }

        cancelTasks(for: id, savingResumeData: false)
        if let path = record?.localPath {
            try? FileManager.default.removeItem(atPath: path)
        }
        do {
            try repository.delete(id: id)
            refresh()
        } catch {
            lastError = error.localizedDescription
        }
    }

    // MARK: - Polling

    private func beginPolling(id: String) {
        guard owns(id) else { return }
        pollingTasks[id]?.cancel()
        pollingTasks[id] = Task { [weak self] in
            await self?.poll(id: id)
        }
    }

    private func poll(id: String) async {
        var delay: Double = 2
        while !Task.isCancelled && owns(id) {
            guard let client else { return }
            guard let record = try? repository.find(id: id), let jobID = record.jobID else {
                return
            }

            do {
                let job = try await client.downloadJob(id: jobID)
                guard !Task.isCancelled else { return }
                try? repository.updateJob(id: id, job: job)
                refresh()

                switch job.status {
                case .ready:
                    try? startArtifactDownload(id: id, jobID: jobID)
                    return
                case .failed, .canceled, .expired:
                    if ConversionReadiness.isReadinessLoss(code: job.errorCode) {
                        onConversionReadinessLost?()
                    }
                    return
                case .queued, .converting:
                    break
                }
            } catch let error as DownloadJobError {
                guard !Task.isCancelled, owns(id) else { return }
                if error.isConversionReadinessLost {
                    onConversionReadinessLost?()
                }
                if error.status == 404 || error.isExpired || error.isUnsupportedMedia
                    || error.isUnprocessableMedia || error.isQueueFull
                    || error.isConversionUnavailable {
                    try? repository.markFailed(
                        id: id,
                        message: error.localizedDescription,
                        code: error.code
                    )
                    refresh()
                    return
                }
            } catch {
                // Transient network failure; keep polling with backoff.
            }

            try? await Task<Never, Never>.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            delay = min(delay * 1.5, 10)
        }
    }

    private func startArtifactDownload(id: String, jobID: String, resumeData: Data? = nil) throws {
        guard owns(id) else { return }
        guard let client else { return }

        let record = try? repository.find(id: id)
        guard ensureFreeSpace(
            expectedBytes: record?.totalBytes,
            alreadyDownloaded: resumeData == nil ? 0 : record?.downloadedBytes ?? 0,
            id: id
        ) else {
            throw DownloadFailureError(DownloadFailureClassifier.storageFailure)
        }

        let task: URLSessionDownloadTask
        if let resumeData, !resumeData.isEmpty {
            task = session.downloadTask(withResumeData: resumeData)
            try? repository.clearResumeData(id: id)
        } else {
            var request = try client.downloadJobFileRequest(id: jobID)
            request.allowsCellularAccess = allowsCellularDownloads
            task = session.downloadTask(with: request)
        }
        try repository.updateState(id: id, state: .downloading)
        task.taskDescription = id
        task.resume()
        refresh()
    }

    private func acknowledgeIfNeeded(id: String) async {
        guard owns(id) else { return }
        guard let record = try? repository.find(id: id),
              record.state == .completed,
              let jobID = record.jobID,
              !record.acknowledged,
              let client else {
            return
        }
        do {
            try await client.acknowledgeDownloadJob(id: jobID)
            try? repository.markAcknowledged(id: id)
            refresh()
        } catch {
            // The acknowledgment is retried the next time the app becomes active.
        }
    }

    private func currentTaskIDs() async -> Set<String> {
        await withCheckedContinuation { continuation in
            session.getAllTasks { tasks in
                for task in tasks {
                    if let id = task.taskDescription, OfflineMedia.owner(of: id) == nil {
                        task.cancel()
                    }
                }
                continuation.resume(returning: Set(tasks.compactMap(\.taskDescription)))
            }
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

    private func ensureFreeSpace(
        expectedBytes: Int64?,
        alreadyDownloaded: Int64,
        id: String
    ) -> Bool {
        let available = availableCapacity()
        if DownloadStoragePolicy.allowsDownload(
            expectedBytes: expectedBytes,
            alreadyDownloaded: alreadyDownloaded,
            availableBytes: available
        ) {
            return true
        }

        let failure = DownloadFailureClassifier.storageFailure
        lastError = failure.message
        if (try? repository.find(id: id)) != nil {
            try? repository.markFailed(
                id: id,
                message: failure.message,
                code: failure.code
            )
        }
        refresh()
        return false
    }

    private func availableCapacity() -> Int64? {
        if let availableCapacityProvider {
            return availableCapacityProvider()
        }
        guard let directory = try? OfflineStorage.downloadsDirectory(),
              let values = try? directory.resourceValues(
                  forKeys: [.volumeAvailableCapacityForImportantUsageKey]
              ),
              let capacity = values.volumeAvailableCapacityForImportantUsage else {
            return nil
        }
        return Int64(capacity)
    }

    private func recomputeStorage() {
        storageBytes = items.filter(\.state.canPlay).reduce(0) { $0 + $1.totalBytes }
        availableBytes = availableCapacity() ?? 0
    }

    // MARK: - Delegate

    nonisolated public func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard let id = downloadTask.taskDescription, OfflineMedia.owner(of: id) != nil,
              let response = downloadTask.response as? HTTPURLResponse,
              [200, 206].contains(response.statusCode) else { return }
        Task { @MainActor [weak self] in
            self?.applyProgress(id: id, written: totalBytesWritten, expected: totalBytesExpectedToWrite)
        }
    }

    private func applyProgress(id: String, written: Int64, expected: Int64) {
        if let index = items.firstIndex(where: { $0.id == id }) {
            if items[index].state == .downloading || items[index].state == .pending {
                items[index].downloadedBytes = written
                if expected > 0 && items[index].totalBytes <= 0 {
                    items[index].totalBytes = expected
                }
                items[index].state = .downloading
            }
        }
        let marker = persistedProgress[id] ?? 0
        if written - marker >= 1_000_000 || expected == written {
            persistedProgress[id] = written
            try? repository.updateProgress(id: id, downloadedBytes: written, totalBytes: 0)
        }
    }

    nonisolated public func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didFinishDownloadingTo location: URL
    ) {
        guard let id = downloadTask.taskDescription, OfflineMedia.owner(of: id) != nil else { return }
        do {
            guard let record = try repository.find(id: id), record.state == .downloading else { return }
            let attributes = try FileManager.default.attributesOfItem(atPath: location.path)
            let size = (attributes[.size] as? NSNumber)?.int64Value ?? 0
            try DownloadResponseValidator.validate(
                downloadTask.response, fileSize: size, expectedSize: record.totalBytes
            )
            let destination = try OfflineStorage.destination(for: id, name: "media." + record.playbackExtension)
            let files = FileManager.default
            if files.fileExists(atPath: destination.path) {
                _ = try files.replaceItemAt(destination, withItemAt: location)
            } else {
                try files.moveItem(at: location, to: destination)
            }
            OfflineStorage.excludeFromBackup(destination)
            try repository.markCompleted(id: id, localPath: destination.path, totalBytes: size)
        } catch {
            handleFailure(id: id, task: downloadTask, error: error)
            return
        }
        Task { @MainActor [weak self] in
            self?.refresh()
            await self?.acknowledgeIfNeeded(id: id)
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
        guard let error, let id = task.taskDescription, OfflineMedia.owner(of: id) != nil else { return }
        handleFailure(id: id, task: task, error: error)
    }

    nonisolated private func handleFailure(id: String, task: URLSessionTask, error: Error) {
        let nsError = error as NSError
        if nsError.domain == NSURLErrorDomain, nsError.code == NSURLErrorCancelled {
            return
        }

        let status = (task.response as? HTTPURLResponse)?.statusCode
        switch status {
        case 409 where (try? repository.find(id: id))?.jobID != nil:
            try? repository.clearResumeData(id: id)
            try? repository.updateState(id: id, state: .converting)
            Task { @MainActor [weak self] in
                self?.beginPolling(id: id)
                self?.refresh()
            }
            return
        case 410:
            try? repository.markFailed(
                id: id,
                message: "The converted file is no longer available. Retry the conversion.",
                code: "EXPIRED",
                serverStatus: DownloadJobStatus.expired.rawValue
            )
            Task { @MainActor [weak self] in
                self?.refresh()
            }
            return
        case 416:
            try? repository.clearResumeData(id: id)
            try? repository.markFailed(
                id: id,
                message: "The download could not be resumed. Retry to download it again.",
                code: "RANGE_INVALID"
            )
            Task { @MainActor [weak self] in
                self?.refresh()
            }
            return
        default:
            break
        }

        let failure = (error as? DownloadFailureError)?.failure
            ?? DownloadFailureClassifier.classify(error, statusCode: status)
        if let data = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data,
           !data.isEmpty {
            try? repository.saveResumeData(
                id: id,
                data: data,
                message: failure.message,
                code: failure.code
            )
        } else {
            try? repository.markFailed(
                id: id,
                message: failure.message,
                code: failure.code
            )
        }
        Task { @MainActor [weak self] in
            self?.refresh()
        }
    }
}
