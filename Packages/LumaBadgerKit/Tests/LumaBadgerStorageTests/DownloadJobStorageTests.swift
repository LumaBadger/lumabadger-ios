import XCTest
import GRDB
@testable import LumaBadgerStorage
import LumaBadgerCore

final class DownloadJobStorageTests: XCTestCase {
    private func makeDatabase() throws -> AppDatabase {
        try AppDatabase(try DatabaseQueue())
    }

    func testJobColumnsExistAfterMigration() throws {
        let database = try makeDatabase()
        let columns = try database.writer.read { db in
            try db.columns(in: "offline_media").map(\.name)
        }
        for name in [
            "job_id",
            "server_status",
            "job_progress",
            "expires_at",
            "error_code",
            "acknowledged",
            "artifact_extension",
            "requested_quality"
        ] {
            XCTAssertTrue(columns.contains(name), "Missing column \(name)")
        }
    }

    func testJobFieldsRoundTrip() throws {
        let database = try makeDatabase()
        let repository = OfflineMediaRepository(database: database)
        let expiry = Date(timeIntervalSince1970: 1_700_000_000)
        let media = OfflineMedia(
            id: "media-1",
            name: "Clip.mkv",
            kind: .video,
            state: .converting,
            totalBytes: 500,
            jobID: "job-1",
            serverStatus: "converting",
            jobProgress: 0.4,
            expiresAt: expiry,
            errorCode: "SOME_CODE",
            acknowledged: true,
            artifactExtension: "mp4",
            requestedQuality: .p720
        )
        try repository.save(media)

        let stored = try XCTUnwrap(repository.find(id: media.id))
        XCTAssertEqual(stored.jobID, "job-1")
        XCTAssertEqual(stored.serverStatus, "converting")
        XCTAssertEqual(stored.jobProgress, 0.4)
        XCTAssertEqual(stored.expiresAt, expiry)
        XCTAssertEqual(stored.errorCode, "SOME_CODE")
        XCTAssertTrue(stored.acknowledged)
        XCTAssertEqual(stored.artifactExtension, "mp4")
        XCTAssertEqual(stored.requestedQuality, .p720)
        XCTAssertEqual(stored.playbackExtension, "mp4")
        XCTAssertTrue(stored.supportsOfflinePlayback)
    }

    func testUpdateJobMapsLifecycle() throws {
        let database = try makeDatabase()
        let repository = OfflineMediaRepository(database: database)
        try repository.save(OfflineMedia(id: "media-1", name: "Clip.mkv", kind: .video))

        let converting = DownloadJob(
            id: "job-1",
            mediaID: "media-1",
            status: .converting,
            profile: "h264_aac",
            fileExtension: "mp4",
            progress: 0.25,
            sizeBytes: 4_096,
            createdAt: Date(timeIntervalSince1970: 1_699_999_900),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_000),
            expiresAt: Date(timeIntervalSince1970: 1_700_000_000)
        )
        try repository.updateJob(id: "media-1", job: converting)

        var record = try XCTUnwrap(repository.find(id: "media-1"))
        XCTAssertEqual(record.state, .converting)
        XCTAssertEqual(record.jobID, "job-1")
        XCTAssertEqual(record.serverStatus, "converting")
        XCTAssertEqual(record.progress, 0.25, accuracy: 0.0001)
        XCTAssertEqual(record.totalBytes, 4_096)
        XCTAssertEqual(record.artifactExtension, "mp4")
        XCTAssertEqual(record.expiresAt, Date(timeIntervalSince1970: 1_700_000_000))

        let ready = DownloadJob(
            id: "job-1",
            mediaID: "media-1",
            status: .ready,
            profile: "h264_aac",
            fileExtension: "mp4",
            progress: 1,
            sizeBytes: 4_096,
            createdAt: Date(timeIntervalSince1970: 1_699_999_900),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_100)
        )
        try repository.updateJob(id: "media-1", job: ready)
        record = try XCTUnwrap(repository.find(id: "media-1"))
        XCTAssertEqual(record.state, .pending)
        XCTAssertEqual(record.serverStatus, "ready")

        let failed = DownloadJob(
            id: "job-1",
            mediaID: "media-1",
            status: .failed,
            profile: "h264_aac",
            fileExtension: "mp4",
            progress: 0.5,
            errorCode: "FFMPEG_UNAVAILABLE",
            errorMessage: "ffmpeg is not installed",
            createdAt: Date(timeIntervalSince1970: 1_699_999_900),
            updatedAt: Date(timeIntervalSince1970: 1_700_000_200)
        )
        try repository.updateJob(id: "media-1", job: failed)
        record = try XCTUnwrap(repository.find(id: "media-1"))
        XCTAssertEqual(record.state, .failed)
        XCTAssertEqual(record.errorCode, "FFMPEG_UNAVAILABLE")
        XCTAssertEqual(record.errorMessage, "ffmpeg is not installed")
    }

    func testExpiredJobUsesDefaultExplanation() throws {
        let database = try makeDatabase()
        let repository = OfflineMediaRepository(database: database)
        try repository.save(OfflineMedia(id: "media-1", name: "Clip.mkv", kind: .video))

        try repository.updateJob(
            id: "media-1",
            job: DownloadJob(
                id: "job-1",
                mediaID: "media-1",
                status: .expired,
                profile: "h264_aac",
                fileExtension: "mp4",
                createdAt: Date(timeIntervalSince1970: 1_699_999_900),
                updatedAt: Date(timeIntervalSince1970: 1_700_000_300)
            )
        )

        let record = try XCTUnwrap(repository.find(id: "media-1"))
        XCTAssertEqual(record.state, .failed)
        XCTAssertEqual(record.serverStatus, "expired")
        XCTAssertEqual(
            record.errorMessage,
            "The converted file expired before it was downloaded."
        )
    }

    func testCompletionAndAcknowledgment() throws {
        let database = try makeDatabase()
        let repository = OfflineMediaRepository(database: database)
        try repository.save(
            OfflineMedia(
                id: "media-1",
                name: "Clip.mkv",
                kind: .video,
                state: .downloading,
                jobID: "job-1",
                serverStatus: "ready",
                artifactExtension: "mp4"
            )
        )

        try repository.markCompleted(
            id: "media-1",
            localPath: "/tmp/Clip.mp4",
            totalBytes: 4_096
        )
        var record = try XCTUnwrap(repository.find(id: "media-1"))
        XCTAssertEqual(record.state, .completed)
        XCTAssertEqual(record.jobProgress, 1)
        XCTAssertEqual(record.serverStatus, "ready")
        XCTAssertEqual(record.localURL?.lastPathComponent, "Clip.mp4")
        XCTAssertFalse(record.acknowledged)

        try repository.markAcknowledged(id: "media-1")
        record = try XCTUnwrap(repository.find(id: "media-1"))
        XCTAssertTrue(record.acknowledged)
    }

    func testMarkFailedStoresErrorCode() throws {
        let database = try makeDatabase()
        let repository = OfflineMediaRepository(database: database)
        try repository.save(OfflineMedia(id: "media-1", name: "Clip.mkv", kind: .video))

        try repository.markFailed(
            id: "media-1",
            message: "Gone",
            code: "EXPIRED",
            serverStatus: "expired"
        )

        let record = try XCTUnwrap(repository.find(id: "media-1"))
        XCTAssertEqual(record.state, .failed)
        XCTAssertEqual(record.errorCode, "EXPIRED")
        XCTAssertEqual(record.serverStatus, "expired")
        XCTAssertEqual(record.errorMessage, "Gone")
    }

    func testLateProgressDoesNotOverwritePausedState() throws {
        let database = try makeDatabase()
        let repository = OfflineMediaRepository(database: database)
        try repository.save(
            OfflineMedia(
                id: "media-1",
                name: "Clip.mkv",
                kind: .video,
                state: .paused,
                totalBytes: 1_000,
                downloadedBytes: 400
            )
        )

        try repository.updateProgress(id: "media-1", downloadedBytes: 500, totalBytes: 1_000)

        let record = try XCTUnwrap(repository.find(id: "media-1"))
        XCTAssertEqual(record.state, .paused)
        XCTAssertEqual(record.downloadedBytes, 500)
    }

    func testConvertingProgressPrefersJobProgress() {
        let media = OfflineMedia(
            id: "media-1",
            name: "Clip.mkv",
            kind: .video,
            state: .converting,
            totalBytes: 1_000,
            jobProgress: 0.3
        )
        XCTAssertEqual(media.progress, 0.3, accuracy: 0.0001)
    }

    func testLegacyRequestedQualityIsNormalized() throws {
        let queue = try DatabaseQueue()
        try AppDatabase.migrator.migrate(queue, upTo: "v10_add_bonjour_identity")
        try queue.write { db in
            for (id, quality) in [("a", "high"), ("b", "medium"), ("c", "low")] {
                try db.execute(
                    sql: """
                        INSERT INTO offline_media
                            (id, name, kind, state, updated_at, requested_quality)
                        VALUES (?, ?, 'video', 'paused', 0, ?)
                        """,
                    arguments: [id, "Clip.mkv", quality]
                )
            }
        }

        let repository = OfflineMediaRepository(database: try AppDatabase(queue))
        XCTAssertEqual(try repository.find(id: "a")?.requestedQuality, .p1080)
        XCTAssertEqual(try repository.find(id: "b")?.requestedQuality, .p720)
        XCTAssertEqual(try repository.find(id: "c")?.requestedQuality, .p480)
    }
}
