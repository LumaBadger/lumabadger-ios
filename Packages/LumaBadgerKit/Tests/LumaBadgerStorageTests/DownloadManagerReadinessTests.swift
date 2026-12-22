import Foundation
import XCTest
import GRDB
@testable import LumaBadgerStorage
import LumaBadgerCore
import LumaBadgerNetwork

private final class StorageMockURLProtocol: URLProtocol {
    nonisolated(unsafe) static var handler: ((URLRequest) throws -> (HTTPURLResponse, Data))?

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        do {
            let (response, data) = try handler(request)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: data)
            client?.urlProtocolDidFinishLoading(self)
        } catch {
            client?.urlProtocol(self, didFailWithError: error)
        }
    }

    override func stopLoading() {}
}

private final class ReadinessSignal: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func record() {
        lock.lock()
        count += 1
        lock.unlock()
    }

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }
}

final class DownloadManagerReadinessTests: XCTestCase {
    private func makeClient() -> LumaBadgerAPIClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StorageMockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        return LumaBadgerAPIClient(
            configuration: APIConfiguration(
                baseURL: URL(string: "http://127.0.0.1:8080")!,
                token: "secret-token"
            ),
            session: session
        )
    }

    @MainActor
    func testCreateFailureWithReadinessCodeSignalsCapabilityRefresh() async throws {
        let database = try AppDatabase(try DatabaseQueue())
        let manager = DownloadManager(database: database)
        let signal = ReadinessSignal()
        manager.onConversionReadinessLost = { signal.record() }
        manager.availableCapacityProvider = { 10 * 1024 * 1024 * 1024 }

        StorageMockURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 503,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            let body = """
            {"error": {"code": "FFMPEG_UNAVAILABLE", "message": "ffmpeg is not installed", "details": null}}
            """
            return (response, Data(body.utf8))
        }
        defer { StorageMockURLProtocol.handler = nil }

        manager.updateClient(makeClient(), serverID: "test")
        let item = MediaItem(id: "media-1", name: "Clip.mkv", path: "/Clip.mkv", kind: .video)
        await manager.startConversion(item: item, quality: .p720)

        XCTAssertEqual(signal.value, 1, "lastError: \(manager.lastError ?? "nil") items: \(manager.items)")
    }

    @MainActor
    func testCreateFailureWithQueueFullCodeDoesNotSignalRefresh() async throws {
        let database = try AppDatabase(try DatabaseQueue())
        let manager = DownloadManager(database: database)
        let signal = ReadinessSignal()
        manager.onConversionReadinessLost = { signal.record() }
        manager.availableCapacityProvider = { 10 * 1024 * 1024 * 1024 }

        StorageMockURLProtocol.handler = { request in
            let response = HTTPURLResponse(
                url: request.url!,
                statusCode: 429,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
            )!
            let body = """
            {"error": {"code": "QUEUE_FULL", "message": "Queue full", "details": null}}
            """
            return (response, Data(body.utf8))
        }
        defer { StorageMockURLProtocol.handler = nil }

        manager.updateClient(makeClient(), serverID: "test")
        let item = MediaItem(id: "media-2", name: "Other.mkv", path: "/Other.mkv", kind: .video)
        await manager.startConversion(item: item, quality: .p720)

        XCTAssertEqual(signal.value, 0)
    }
}

extension DownloadManagerReadinessTests {
    @MainActor
    func testSameMediaOnTwoServersAndRenamedServer() async throws {
        let database = try AppDatabase(try DatabaseQueue())
        let repository = OfflineMediaRepository(database: database)
        let first = OfflineMedia.storageID(serverID: "A", mediaID: "same")
        let second = OfflineMedia.storageID(serverID: "B", mediaID: "same")
        XCTAssertNotEqual(first, second)
        for id in [first, second, "same"] {
            try repository.save(OfflineMedia(id: id, name: "movie.mp4", kind: .video, state: .paused))
        }
        let manager = DownloadManager(database: database)
        manager.updateClient(makeClient(), serverID: "A")
        XCTAssertEqual(manager.record(for: "same")?.id, first)
        XCTAssertEqual(manager.record(for: "same")?.mediaID, "same")
        XCTAssertFalse(manager.owns("same"))
        manager.updateClient(makeClient(), serverID: "B")
        XCTAssertEqual(manager.record(for: "same")?.id, second)
        XCTAssertFalse(manager.owns(first))
        manager.resumeJob(id: first)
        await manager.retryConversion(id: first)
        XCTAssertEqual(try repository.find(id: first)?.state, .paused)
        manager.updateClient(makeClient(), serverID: "renamed")
        XCTAssertNil(manager.record(for: "same"))
        manager.updateClient(nil, serverID: nil)
        XCTAssertFalse(manager.owns(second))
        XCTAssertEqual(try repository.all().count, 3)
    }

    func testLegacyDownloadMigrationKeepsFilesWithoutReusingJobs() throws {
        let queue = try DatabaseQueue()
        try AppDatabase.migrator.migrate(queue, upTo: "v12_drop_watch_progress")
        try queue.write { db in
            for state in ["completed", "downloading", "converting"] {
                try db.execute(sql: """
                    INSERT INTO offline_media
                        (id, name, kind, state, local_path, updated_at, job_id, resume_data)
                    VALUES (?, 'movie.mp4', 'video', ?, 'local.mp4', 0, 'old', x'01')
                    """, arguments: [state, state])
            }
        }
        let repository = OfflineMediaRepository(database: try AppDatabase(queue))
        let completed = try XCTUnwrap(repository.find(id: "completed"))
        XCTAssertNil(completed.serverID)
        XCTAssertEqual(completed.localPath, "local.mp4")
        XCTAssertEqual(completed.state, .completed)
        for item in try repository.all() {
            XCTAssertNil(item.jobID)
            XCTAssertNil(item.resumeData)
            if item.id != "completed" {
                XCTAssertEqual(item.state, .failed)
                XCTAssertEqual(item.errorCode, "UNASSIGNED")
            }
        }
    }

    func testTransferProgressCannotReplaceExpectedMediaLength() throws {
        let repository = OfflineMediaRepository(database: try AppDatabase(try DatabaseQueue()))
        try repository.save(OfflineMedia(id: "clip", name: "clip.mp4", kind: .video,
                                         state: .downloading, totalBytes: 5000))
        try repository.updateProgress(id: "clip", downloadedBytes: 20, totalBytes: 20)
        XCTAssertEqual(try repository.find(id: "clip")?.totalBytes, 5000)
    }
}

private final class CompletedHTTPTask: URLSessionDownloadTask, @unchecked Sendable {
    var simulatedResponse: HTTPURLResponse?
    override var response: URLResponse? { simulatedResponse }
}

extension DownloadManagerReadinessTests {
    @MainActor
    func testHTTPErrorWithoutTransportErrorNeverPublishesOrAcknowledges() throws {
        let database = try AppDatabase(try DatabaseQueue())
        let repository = OfflineMediaRepository(database: database)
        let manager = DownloadManager(database: database)
        let location = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("{}".utf8).write(to: location)
        defer { try? FileManager.default.removeItem(at: location) }
        for isJob in [true, false] {
            for (status, code) in [(401, "AUTH_REQUIRED"), (403, "ACCESS_DENIED"),
                                   (404, "NOT_FOUND"), (410, "EXPIRED"), (416, "RANGE_INVALID"),
                                   (503, "SERVER_ERROR")] {
                let id = OfflineMedia.storageID(serverID: "server", mediaID: UUID().uuidString)
                try repository.save(OfflineMedia(id: id, name: "movie.mp4", kind: .video,
                                                state: .downloading, jobID: isJob ? "job" : nil))
                let task = CompletedHTTPTask()
                task.taskDescription = id
                task.simulatedResponse = HTTPURLResponse(url: URL(string: "https://example.org/file")!,
                                                        statusCode: status, httpVersion: nil, headerFields: nil)
                manager.urlSession(.shared, downloadTask: task, didFinishDownloadingTo: location)
                manager.urlSession(.shared, task: task, didCompleteWithError: nil)
                let record = try XCTUnwrap(repository.find(id: id))
                XCTAssertEqual(record.state, .failed)
                XCTAssertEqual(record.errorCode, code)
                XCTAssertFalse(record.acknowledged)
                XCTAssertNil(record.localPath)
                XCTAssertTrue(FileManager.default.fileExists(atPath: location.path))
            }
        }
    }
}

extension DownloadManagerReadinessTests {
    @MainActor
    func testReconnectPreservesPausedReadyArtifact() async throws {
        let database = try AppDatabase(try DatabaseQueue())
        let repository = OfflineMediaRepository(database: database)
        let id = OfflineMedia.storageID(serverID: "server", mediaID: "item")
        try repository.save(OfflineMedia(id: id, name: "clip.mkv", kind: .video, state: .paused,
                                         jobID: "job", serverStatus: "ready"))
        let manager = DownloadManager(database: database)
        manager.updateClient(makeClient(), serverID: "server")
        await manager.resumePendingJobs()
        XCTAssertEqual(try repository.find(id: id)?.state, .paused)
    }
}
