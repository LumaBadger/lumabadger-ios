import Foundation
import XCTest
@testable import LumaBadgerCore

final class ResumePolicyTests: XCTestCase {
    func testShortProgressRestarts() {
        XCTAssertEqual(ResumePolicy.decision(position: 0, duration: 600), .restart)
        XCTAssertEqual(ResumePolicy.decision(position: 29.9, duration: 600), .restart)
    }

    func testMidProgressOffersResume() {
        XCTAssertEqual(ResumePolicy.decision(position: 30, duration: 600), .resume(at: 30))
        XCTAssertEqual(ResumePolicy.decision(position: 539.9, duration: 600), .resume(at: 539.9))
    }

    func testNinetyPercentIsComplete() {
        XCTAssertEqual(ResumePolicy.decision(position: 600 * 0.9, duration: 600), .completed)
        XCTAssertEqual(ResumePolicy.decision(position: 599, duration: 600), .completed)
    }

    func testUnknownDurationResumes() {
        XCTAssertEqual(ResumePolicy.decision(position: 120, duration: nil), .resume(at: 120))
    }

    func testNegativePositionRestarts() {
        XCTAssertEqual(ResumePolicy.decision(position: -5, duration: 100), .restart)
    }
}

final class MediaGeometryTests: XCTestCase {
    func testPortraitAndLandscapeAspectRatio() {
        let portrait = MediaItem(id: "1", name: "Clip", path: "/Clip", kind: .video, width: 1080, height: 1920)
        XCTAssertEqual(portrait.displayAspectRatio ?? 0, 0.5625, accuracy: 0.0001)

        let landscape = MediaItem(id: "2", name: "Film", path: "/Film", kind: .video, width: 1920, height: 1080)
        XCTAssertEqual(landscape.displayAspectRatio ?? 0, 1.7777778, accuracy: 0.0001)

        let square = MediaItem(id: "3", name: "Square", path: "/Square", kind: .video, width: 1000, height: 1000)
        XCTAssertEqual(square.displayAspectRatio ?? 0, 1, accuracy: 0.0001)
    }

    func testRotationSwapsEffectiveAspectRatio() {
        let rotated = MediaItem(
            id: "4",
            name: "Phone Video",
            path: "/Phone",
            kind: .video,
            width: 1920,
            height: 1080,
            rotationDegrees: 90
        )
        XCTAssertEqual(rotated.displayAspectRatio ?? 0, 0.5625, accuracy: 0.0001)
    }

    func testFittedSizeLetterboxesWideVideo() {
        let bounds = CGSize(width: 400, height: 800)
        let fitted = AspectRatioLayout.fittedSize(aspectRatio: 16.0 / 9.0, in: bounds)
        XCTAssertEqual(fitted.width, 400, accuracy: 0.001)
        XCTAssertEqual(fitted.height, 225, accuracy: 0.001)

        let rect = AspectRatioLayout.videoRect(aspectRatio: 16.0 / 9.0, in: bounds)
        XCTAssertEqual(rect.origin.y, 287.5, accuracy: 0.001)
    }
}

final class OfflineMediaTests: XCTestCase {
    func testPlayableLocalURLRequiresCompletedStateAndExistingFile() throws {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try Data("media".utf8).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let completed = OfflineMedia(
            id: "completed",
            name: "Movie.mp4",
            kind: .video,
            state: .completed,
            localPath: url.path
        )
        XCTAssertEqual(completed.playableLocalURL, url)

        let unsupported = OfflineMedia(
            id: "unsupported",
            name: "Movie.mkv",
            kind: .video,
            state: .completed,
            localPath: url.path
        )
        XCTAssertNil(unsupported.playableLocalURL)

        let downloading = OfflineMedia(
            id: "downloading",
            name: "Movie.mp4",
            kind: .video,
            state: .downloading,
            localPath: url.path
        )
        XCTAssertNil(downloading.playableLocalURL)

        let missing = OfflineMedia(
            id: "missing",
            name: "Movie.mp4",
            kind: .video,
            state: .completed,
            localPath: url.appendingPathExtension("missing").path
        )
        XCTAssertNil(missing.playableLocalURL)
    }

    func testOfflineCompatibilityDetectsUnsupportedContainer() {
        let supported = OfflineMedia(id: "1", name: "Song.M4A", kind: .audio)
        let unsupported = OfflineMedia(id: "2", name: "Song.flac", kind: .audio)
        XCTAssertTrue(supported.supportsOfflinePlayback)
        XCTAssertFalse(unsupported.supportsOfflinePlayback)
        XCTAssertEqual(supported.fileExtension, "m4a")
    }
}

final class MediaCompatibilityTests: XCTestCase {
    func testImageItemsAreSeparatedFromPlayableMedia() {
        let listing = BrowseListing(
            path: "/Photos",
            parentPath: "/",
            items: [
                MediaItem(id: "1", name: "Clip.mp4", path: "/Clip.mp4", kind: .video),
                MediaItem(id: "2", name: "Poster.jpg", path: "/Poster.jpg", kind: .image)
            ]
        )
        XCTAssertEqual(listing.imageItems.map(\.name), ["Poster.jpg"])
        XCTAssertEqual(listing.items.count, 2)
    }

    func testOfflinePlaybackCompatibilityUsesContainers() {
        let mp4 = MediaItem(id: "1", name: "Movie.MP4", path: "/Movie.MP4", kind: .video)
        let mkv = MediaItem(id: "2", name: "Movie.mkv", path: "/Movie.mkv", kind: .video)
        let flac = MediaItem(id: "3", name: "Song.flac", path: "/Song.flac", kind: .audio)
        let image = MediaItem(id: "4", name: "Photo.jpg", path: "/Photo.jpg", kind: .image)

        XCTAssertTrue(mp4.supportsOfflinePlayback)
        XCTAssertFalse(mkv.supportsOfflinePlayback)
        XCTAssertFalse(flac.supportsOfflinePlayback)
        XCTAssertFalse(image.supportsOfflinePlayback)
        XCTAssertEqual(mp4.fileExtension, "mp4")
    }

    func testNativeAudioContainersSupportOfflinePlayback() {
        let native = ["Song.m4a", "Song.aac", "Song.adts", "Song.mp3", "Song.wav", "Song.aiff", "Song.aif", "Song.caf"]
        for name in native {
            let item = MediaItem(id: name, name: name, path: "/\(name)", kind: .audio)
            XCTAssertTrue(item.supportsOfflinePlayback, "\(name) should be AVFoundation-native")
        }

        for name in ["Song.flac", "Song.opus", "Song.ogg"] {
            let item = MediaItem(id: name, name: name, path: "/\(name)", kind: .audio)
            XCTAssertFalse(item.supportsOfflinePlayback, "\(name) should stay server-transcoded")
        }
    }

    func testUnknownBrowseKindFallsBackToOther() throws {
        let json = """
        {
          "id": "1",
          "name": "Mystery",
          "path": "/Mystery",
          "kind": "hologram",
          "sizeBytes": null,
          "modifiedAt": null
        }
        """
        let item = try JSONDecoder().decode(MediaItem.self, from: Data(json.utf8))
        XCTAssertEqual(item.kind, .other)
    }
}

final class AudioSessionPolicyTests: XCTestCase {
    func testInterruptionBeganPausesOnlyWhenPlaying() {
        XCTAssertEqual(AudioSessionPolicy.response(to: .began, wasPlaying: true), .pause)
        XCTAssertEqual(AudioSessionPolicy.response(to: .began, wasPlaying: false), .none)
    }

    func testInterruptionEndResumesOnlyWhenPreviouslyPlayingAndAllowed() {
        XCTAssertEqual(
            AudioSessionPolicy.response(to: .ended(shouldResume: true), wasPlaying: true),
            .resume
        )
        XCTAssertEqual(
            AudioSessionPolicy.response(to: .ended(shouldResume: true), wasPlaying: false),
            .none
        )
        XCTAssertEqual(
            AudioSessionPolicy.response(to: .ended(shouldResume: false), wasPlaying: true),
            .none
        )
    }

    func testHeadphoneDisconnectPausesWithoutAutoResuming() {
        XCTAssertEqual(
            AudioSessionPolicy.response(to: .oldDeviceUnavailable, wasPlaying: true),
            .pause
        )
        XCTAssertEqual(
            AudioSessionPolicy.response(to: .oldDeviceUnavailable, wasPlaying: false),
            .none
        )
        XCTAssertEqual(
            AudioSessionPolicy.response(to: .newDeviceAvailable, wasPlaying: false),
            .none
        )
        XCTAssertEqual(AudioSessionPolicy.response(to: .other, wasPlaying: true), .none)
    }
}

final class HistoryEntryTests: XCTestCase {
    func testProgressAndCompletion() {
        let entry = HistoryEntry(
            mediaID: "m1",
            name: "Movie",
            kind: .video,
            available: true,
            positionSeconds: 300,
            durationSeconds: 600,
            updatedAt: Date()
        )
        XCTAssertEqual(entry.progressFraction, 0.5, accuracy: 0.0001)
        XCTAssertFalse(entry.isCompleted)

        let finished = HistoryEntry(
            mediaID: "m2",
            name: "Movie",
            kind: .video,
            available: true,
            positionSeconds: 590,
            durationSeconds: 600,
            updatedAt: Date()
        )
        XCTAssertTrue(finished.isCompleted)
    }
}

final class ServerEndpointSelectionTests: XCTestCase {
    private let bonjour = ServerEndpoint(url: URL(string: "http://studio.local:8080")!, kind: .bonjour)
    private let lan = ServerEndpoint(url: URL(string: "http://192.168.1.20:8080")!, kind: .lan)
    private let external = ServerEndpoint(url: URL(string: "https://media.example.com")!, kind: .external)
    private let manual = ServerEndpoint(url: URL(string: "https://vpn.example.com")!, kind: .manual)

    func testLocalNetworkPrefersLocalAddresses() {
        let ordered = ServerEndpointSelection.ordered(
            [external, manual, lan, bonjour],
            context: .localNetwork
        )
        XCTAssertEqual(ordered.map(\.kind), [.bonjour, .lan, .manual, .external])
    }

    func testRemoteNetworkPrefersExternalAddresses() {
        let ordered = ServerEndpointSelection.ordered(
            [lan, bonjour, external, manual],
            context: .remoteNetwork
        )
        XCTAssertEqual(ordered.map(\.kind), [.external, .manual, .bonjour, .lan])
    }

    func testRecentSuccessWinsAndRecentFailureMovesBack() {
        var successful = external
        successful.lastSucceededAt = Date(timeIntervalSince1970: 200)
        var failed = lan
        failed.lastFailedAt = Date(timeIntervalSince1970: 300)

        let ordered = ServerEndpointSelection.ordered(
            [failed, bonjour, successful],
            context: .localNetwork
        )
        XCTAssertEqual(ordered.map(\.kind), [.external, .bonjour, .lan])
    }

    func testFailureOverridesPriorSuccessUntilRecovery() {
        var candidate = lan
        candidate.lastSucceededAt = Date(timeIntervalSince1970: 10)
        candidate.lastFailedAt = Date(timeIntervalSince1970: 20)
        XCTAssertEqual(ServerEndpointSelection.ordered([candidate, external], context: .localNetwork).first, external)
        candidate.lastSucceededAt = Date(timeIntervalSince1970: 30)
        XCTAssertEqual(ServerEndpointSelection.ordered([candidate, external], context: .localNetwork).first, candidate)
    }

    func testMostRecentSuccessIsTriedFirst() {
        var older = lan
        older.lastSucceededAt = Date(timeIntervalSince1970: 100)
        var newer = external
        newer.lastSucceededAt = Date(timeIntervalSince1970: 200)

        let ordered = ServerEndpointSelection.ordered(
            [older, newer],
            context: .localNetwork
        )
        XCTAssertEqual(ordered.map(\.kind), [.external, .lan])
    }

    func testEqualEndpointsKeepSavedOrder() {
        let secondLAN = ServerEndpoint(url: URL(string: "http://192.168.1.21:8080")!, kind: .lan)
        let ordered = ServerEndpointSelection.ordered(
            [bonjour, lan, secondLAN],
            context: .localNetwork
        )
        XCTAssertEqual(ordered.map(\.url), [bonjour.url, lan.url, secondLAN.url])
    }

    func testExplicitPreferenceIsTriedFirst() {
        let ordered = ServerEndpointSelection.ordered(
            [bonjour, lan, external, manual],
            context: .localNetwork,
            preferring: external.id
        )
        XCTAssertEqual(ordered.map(\.kind), [.external, .bonjour, .lan, .manual])
    }

    func testUnknownPreferenceLeavesOrderUnchanged() {
        let ordered = ServerEndpointSelection.ordered(
            [bonjour, lan, external],
            context: .localNetwork,
            preferring: UUID()
        )
        XCTAssertEqual(ordered.map(\.kind), [.bonjour, .lan, .external])
    }
}

final class OfflineDownloadPlanTests: XCTestCase {
    private let playableVideo = MediaItem(
        id: "1",
        name: "Movie.mp4",
        path: "/Movie.mp4",
        kind: .video
    )

    private let unsupportedVideo = MediaItem(
        id: "2",
        name: "Movie.mkv",
        path: "/Movie.mkv",
        kind: .video
    )

    func testPlayableVideoUsesRenditionWhenAvailable() {
        let plan = OfflineDownloadPlan(
            item: playableVideo,
            requestedQuality: .p720,
            supportsDownloadJobs: true,
            supportsQualityRenditions: true
        )
        XCTAssertEqual(plan.action, .convert)
        XCTAssertEqual(plan.quality, .p720)
    }

    func testPlayableVideoDownloadsOriginalWithoutRenditionSupport() {
        let plan = OfflineDownloadPlan(
            item: playableVideo,
            requestedQuality: .p720,
            supportsDownloadJobs: true,
            supportsQualityRenditions: false
        )
        XCTAssertEqual(plan.action, .directDownload)
        XCTAssertEqual(plan.quality, .original)
    }

    func testUnsupportedVideoConvertsAtRequestedQuality() {
        let plan = OfflineDownloadPlan(
            item: unsupportedVideo,
            requestedQuality: .p480,
            supportsDownloadJobs: true,
            supportsQualityRenditions: true
        )
        XCTAssertEqual(plan.action, .convert)
        XCTAssertEqual(plan.quality, .p480)
    }

    func testAudioIgnoresRenditionQuality() {
        let native = MediaItem(id: "3", name: "Song.m4a", path: "/Song.m4a", kind: .audio)
        let lossless = MediaItem(id: "4", name: "Song.flac", path: "/Song.flac", kind: .audio)

        let direct = OfflineDownloadPlan(
            item: native,
            requestedQuality: .p1080,
            supportsDownloadJobs: true,
            supportsQualityRenditions: true
        )
        XCTAssertEqual(direct.action, .directDownload)
        XCTAssertEqual(direct.quality, .original)

        let converted = OfflineDownloadPlan(
            item: lossless,
            requestedQuality: .p1080,
            supportsDownloadJobs: true,
            supportsQualityRenditions: true
        )
        XCTAssertEqual(converted.action, .convert)
        XCTAssertEqual(converted.quality, .original)
    }

    func testUnsupportedVideoWithoutJobsIsUnavailable() {
        let plan = OfflineDownloadPlan(
            item: unsupportedVideo,
            requestedQuality: .original,
            supportsDownloadJobs: false,
            supportsQualityRenditions: false
        )
        XCTAssertEqual(plan.action, .unavailable)
        XCTAssertEqual(plan.quality, .original)
    }

    func testRenditionRequiresDownloadJobSupport() {
        let playable = OfflineDownloadPlan(
            item: playableVideo,
            requestedQuality: .p720,
            supportsDownloadJobs: false,
            supportsQualityRenditions: true
        )
        XCTAssertEqual(playable.action, .directDownload)
        XCTAssertEqual(playable.quality, .original)

        let unsupported = OfflineDownloadPlan(
            item: unsupportedVideo,
            requestedQuality: .p720,
            supportsDownloadJobs: false,
            supportsQualityRenditions: true
        )
        XCTAssertEqual(unsupported.action, .unavailable)
        XCTAssertEqual(unsupported.quality, .original)
    }
}
