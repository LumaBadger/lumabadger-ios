import XCTest
import AVFoundation
import LumaBadgerCore
import LumaBadgerNetwork
@testable import LumaBadgerPlayer

@MainActor
final class PlaybackControllerTests: XCTestCase {
    private func makeController(quality: String? = nil) -> PlaybackController {
        let configuration = APIConfiguration(baseURL: URL(string: "http://127.0.0.1:8080")!)
        let client = LumaBadgerAPIClient(configuration: configuration)
        return PlaybackController(
            mediaID: "media-1",
            title: "Sample Clip",
            client: client,
            quality: quality
        )
    }

    func testInitialStateIsIdleAndAspectFit() {
        let controller = makeController()
        XCTAssertEqual(controller.status, .idle)
        XCTAssertEqual(controller.currentTime, 0)
        XCTAssertNil(controller.suggestedStart)
        XCTAssertEqual(controller.gravity, .resizeAspect)
        XCTAssertTrue(controller.subtitles.isEmpty)
    }

    func testStallWatchdogUsesDefaultWithoutTargetDuration() {
        XCTAssertEqual(PlaybackController.stallWatchdogSeconds(for: nil), 30)
        XCTAssertEqual(PlaybackController.stallWatchdogSeconds(for: 0), 30)
        XCTAssertEqual(PlaybackController.stallWatchdogSeconds(for: .infinity), 30)
    }

    func testStallWatchdogExceedsTargetDuration() {
        XCTAssertEqual(PlaybackController.stallWatchdogSeconds(for: 4), 30)
        XCTAssertEqual(PlaybackController.stallWatchdogSeconds(for: 10), 30)
        XCTAssertEqual(PlaybackController.stallWatchdogSeconds(for: 20), 40)
        XCTAssertEqual(PlaybackController.stallWatchdogSeconds(for: 45), 90)
    }

    func testSeekableRangeConvertsAndMergesContiguousCMTimeRanges() {
        let ranges = [
            CMTimeRange(
                start: CMTime(seconds: 0, preferredTimescale: 600),
                duration: CMTime(seconds: 4, preferredTimescale: 600)
            ),
            CMTimeRange(
                start: CMTime(seconds: 4, preferredTimescale: 600),
                duration: CMTime(seconds: 4, preferredTimescale: 600)
            )
        ]
        XCTAssertEqual(PlaybackController.mergedTimeRange(from: ranges), 0...8)
    }

    func testSeekableRangeIgnoresEmptyAndNegativeCMTimeRanges() {
        let ranges = [
            CMTimeRange(start: .zero, duration: .zero),
            CMTimeRange(
                start: CMTime(seconds: -4, preferredTimescale: 600),
                duration: CMTime(seconds: 4, preferredTimescale: 600)
            )
        ]
        XCTAssertNil(PlaybackController.mergedTimeRange(from: ranges))
    }

    func testResolvedTimeRangeRetainsPreviousSnapshotOnEmptyUpdate() {
        let previous = 0.0...120.0
        XCTAssertEqual(
            PlaybackController.resolvedTimeRange(from: [], previous: previous),
            previous
        )
        XCTAssertEqual(
            PlaybackController.resolvedTimeRange(
                from: [CMTimeRange(start: .zero, duration: .zero)],
                previous: previous
            ),
            previous
        )
    }

    func testResolvedTimeRangeAdoptsNextNonEmptySnapshot() {
        let next = CMTimeRange(
            start: CMTime(seconds: 4, preferredTimescale: 600),
            duration: CMTime(seconds: 4, preferredTimescale: 600)
        )
        XCTAssertEqual(
            PlaybackController.resolvedTimeRange(from: [next], previous: 0.0...120.0),
            4.0...8.0
        )
        XCTAssertNil(PlaybackController.resolvedTimeRange(from: [], previous: nil))
    }

    func testScrubbableRangeTracksProducedEdge() {
        XCTAssertEqual(
            PlaybackController.scrubbableRange(seekable: 0...120, duration: 600),
            0...120
        )
        XCTAssertEqual(
            PlaybackController.scrubbableRange(seekable: nil, duration: 600),
            0...600
        )
        XCTAssertEqual(
            PlaybackController.scrubbableRange(seekable: 0...700, duration: 600),
            0...600
        )
        XCTAssertEqual(
            PlaybackController.scrubbableRange(seekable: 0...0, duration: 0),
            0...1
        )
    }

    func testSeekClampsToProducedEdgeAndDuration() {
        XCTAssertEqual(
            PlaybackController.clampedSeekTime(300, duration: 600, seekableRange: 0...120),
            120
        )
        XCTAssertEqual(
            PlaybackController.clampedSeekTime(60, duration: 600, seekableRange: 0...120),
            60
        )
        XCTAssertEqual(
            PlaybackController.clampedSeekTime(-5, duration: 600, seekableRange: 0...120),
            0
        )
        XCTAssertEqual(
            PlaybackController.clampedSeekTime(900, duration: 600, seekableRange: nil),
            600
        )
        XCTAssertEqual(
            PlaybackController.clampedSeekTime(300, duration: 0, seekableRange: 0...120),
            120
        )
        XCTAssertEqual(
            PlaybackController.clampedSeekTime(30, duration: 600, seekableRange: 0...0),
            0
        )
    }

    func testTransportIsIgnoredBeforePreparation() {
        let controller = makeController(quality: "720p")
        controller.start(from: 120)
        controller.togglePlayPause()
        controller.seek(to: 60)
        XCTAssertEqual(controller.status, .idle)
        XCTAssertEqual(controller.currentTime, 0)
    }

    func testSeekClampsToAvailableDuration() {
        let controller = makeController()
        controller.seek(to: -30)
        XCTAssertEqual(controller.currentTime, 0)
    }

    func testRetryIsIgnoredBeforeFailure() async {
        let controller = makeController()
        await controller.retry()
        XCTAssertEqual(controller.status, .idle)
    }

    func testRetryRecoversAfterPreparationFailure() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlayerMockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let client = LumaBadgerAPIClient(
            configuration: APIConfiguration(baseURL: URL(string: "http://127.0.0.1:8080")!),
            session: session
        )

        PlayerMockURLProtocol.handler = { _ in
            throw URLError(.notConnectedToInternet)
        }
        let controller = PlaybackController(mediaID: "media-1", title: "Clip", client: client)
        await controller.prepare()

        guard case .failed = controller.status else {
            return XCTFail("Expected preparation to fail")
        }

        PlayerMockURLProtocol.handler = { request in
            let url = request.url!
            let body: String
            if url.path.hasSuffix("/playback/session") {
                body = """
                {"mode":"hls","session_id":"session-1",\
                "playlist_url":"http://127.0.0.1:8080/v/stream.m3u8",\
                "video_encoder":"h264_videotoolbox","remux":false,"audio_only":false,\
                "start_seconds":0,"duration_seconds":600,"resume_position_seconds":0,\
                "subtitle_tracks":[]}
                """
            } else if url.path.contains("/media/") {
                body = #"{"format_name":"mp4","duration_seconds":600,"streams":[]}"#
            } else {
                body = #"{"items":[]}"#
            }
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(body.utf8))
        }

        await controller.retry()
        XCTAssertEqual(controller.status, .ready)
    }

    func testResumeStrategySeeksWhenTargetWithinSeekableRange() {
        XCTAssertFalse(
            PlaybackController.shouldWaitForServer(target: 60, seekable: 0...120, mode: .hls)
        )
        XCTAssertFalse(
            PlaybackController.shouldWaitForServer(target: 120, seekable: 0...120, mode: .hls)
        )
        XCTAssertTrue(
            PlaybackController.shouldWaitForServer(target: 132, seekable: 0...120, mode: .hls)
        )
    }

    func testResumeStrategyWaitsWithoutSeekableRangeForHLS() {
        XCTAssertTrue(
            PlaybackController.shouldWaitForServer(target: 10, seekable: nil, mode: .hls)
        )
    }

    func testResumeStrategyAlwaysSeeksForDirectOrUnknownMode() {
        XCTAssertFalse(
            PlaybackController.shouldWaitForServer(target: 132, seekable: nil, mode: .direct)
        )
        XCTAssertFalse(
            PlaybackController.shouldWaitForServer(target: 132, seekable: 0...10, mode: nil)
        )
    }

    func testServerProducedSatisfiedAllowsHalfSecondSlack() {
        XCTAssertTrue(PlaybackController.serverProducedSatisfied(
            startSeconds: 0, produced: 132, target: 132
        ))
        XCTAssertTrue(PlaybackController.serverProducedSatisfied(
            startSeconds: 0, produced: 131.6, target: 132
        ))
        XCTAssertFalse(PlaybackController.serverProducedSatisfied(
            startSeconds: 0, produced: 131, target: 132
        ))
        XCTAssertFalse(PlaybackController.serverProducedSatisfied(
            startSeconds: 0, produced: .infinity, target: 132
        ))
    }

    func testServerProducedSatisfiedUsesSessionStartOffset() {
        XCTAssertTrue(PlaybackController.serverProducedSatisfied(
            startSeconds: 100, produced: 32, target: 132
        ))
        XCTAssertFalse(PlaybackController.serverProducedSatisfied(
            startSeconds: 100, produced: 31, target: 132
        ))
        XCTAssertFalse(PlaybackController.serverProducedSatisfied(
            startSeconds: .infinity, produced: 32, target: 132
        ))
    }

    func testResumePollIntervalClampsToContractBounds() {
        XCTAssertEqual(PlaybackController.resumePollInterval(targetDuration: nil), 2)
        XCTAssertEqual(PlaybackController.resumePollInterval(targetDuration: 0), 1)
        XCTAssertEqual(PlaybackController.resumePollInterval(targetDuration: 4), 4)
        XCTAssertEqual(PlaybackController.resumePollInterval(targetDuration: 30), 6)
    }

    func testKeepalivePollIntervalUsesSessionExpiry() {
        XCTAssertEqual(PlaybackController.keepalivePollInterval(expiresInSeconds: 60), 30)
        XCTAssertEqual(PlaybackController.keepalivePollInterval(expiresInSeconds: 20), 10)
        XCTAssertEqual(PlaybackController.keepalivePollInterval(expiresInSeconds: 2), 1)
        XCTAssertEqual(PlaybackController.keepalivePollInterval(expiresInSeconds: 0), 5)
        XCTAssertEqual(PlaybackController.keepalivePollInterval(expiresInSeconds: .infinity), 5)
    }

    func testStallExtensionRequiresNewProgressAndIsBounded() {
        XCTAssertTrue(PlaybackController.shouldExtendStall(
            producedSeconds: 12, lastProducedSeconds: 8, extensions: 0
        ))
        XCTAssertFalse(PlaybackController.shouldExtendStall(
            producedSeconds: 8, lastProducedSeconds: 8, extensions: 0
        ))
        XCTAssertFalse(PlaybackController.shouldExtendStall(
            producedSeconds: 12, lastProducedSeconds: 8, extensions: 2
        ))
        XCTAssertFalse(PlaybackController.shouldExtendStall(
            producedSeconds: .infinity, lastProducedSeconds: 8, extensions: 0
        ))
    }

    func testResolveResumeTargetClampsToDuration() {
        XCTAssertEqual(PlaybackController.resolveResumeTarget(132, duration: 600), 132)
        XCTAssertEqual(PlaybackController.resolveResumeTarget(700, duration: 600), 600)
        XCTAssertEqual(PlaybackController.resolveResumeTarget(-5, duration: 600), 0)
        XCTAssertEqual(PlaybackController.resolveResumeTarget(.nan, duration: 600), 0)
        XCTAssertEqual(PlaybackController.resolveResumeTarget(132, duration: 0), 132)
    }

    func testResumePreparationProgressClamps() {
        let waiting = PlaybackController.ResumePreparation(
            targetSeconds: 100,
            producedSeconds: 40,
            phase: .waitingForServer
        )
        XCTAssertEqual(waiting.progress, 0.4, accuracy: 0.0001)
        let satisfied = PlaybackController.ResumePreparation(
            targetSeconds: 100,
            producedSeconds: 140,
            phase: .waitingForServer
        )
        XCTAssertEqual(satisfied.progress, 1)
        let attaching = PlaybackController.ResumePreparation(
            targetSeconds: 0,
            producedSeconds: 0,
            phase: .attaching
        )
        XCTAssertEqual(attaching.progress, 1)
        let offset = PlaybackController.ResumePreparation(
            targetSeconds: 100,
            producedSeconds: 40,
            startSeconds: 40,
            phase: .waitingForServer
        )
        XCTAssertEqual(offset.progress, 0.8, accuracy: 0.0001)
    }

    func testResumeDeadlineDefaultsToTenMinutes() {
        XCTAssertEqual(makeController().resumeWaitDeadline, 600)
    }

    func testCancelResumePreparationIsSafeWhenIdle() {
        let controller = makeController()
        controller.cancelResumePreparation()
        XCTAssertNil(controller.resumePreparation)
        XCTAssertNil(controller.resumeWaitMessage)
    }

    func testPrepareRetriesRateLimitedSessionUsingRetryAfter() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlayerMockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let client = LumaBadgerAPIClient(
            configuration: APIConfiguration(baseURL: URL(string: "http://127.0.0.1:8080")!),
            session: session
        )
        let attempts = LockedAttempts()

        PlayerMockURLProtocol.handler = { request in
            let url = request.url!
            let body: String
            let status: Int
            var headers = ["Content-Type": "application/json"]
            if url.path.hasSuffix("/playback/session") {
                if attempts.increment() <= 2 {
                    status = 429
                    headers["Retry-After"] = "0"
                    body = """
                    {"error":{"code":"RATE_LIMITED","message":"Try again later",\
                    "details":null}}
                    """
                } else {
                    status = 201
                    body = """
                    {"mode":"hls","session_id":"session-1",\
                    "playlist_url":"http://127.0.0.1:8080/v/stream.m3u8",\
                    "video_encoder":"h264_videotoolbox","remux":false,"audio_only":false,\
                    "start_seconds":0,"duration_seconds":600,"resume_position_seconds":0,\
                    "subtitle_tracks":[]}
                    """
                }
            } else if url.path.contains("/media/") {
                status = 200
                body = #"{"format_name":"matroska","duration_seconds":600,"streams":[]}"#
            } else {
                status = 200
                body = #"{"items":[]}"#
            }
            let response = HTTPURLResponse(
                url: url,
                statusCode: status,
                httpVersion: nil,
                headerFields: headers
            )!
            return (response, Data(body.utf8))
        }

        let controller = PlaybackController(mediaID: "media-1", title: "Clip", client: client)
        await controller.prepare()

        XCTAssertEqual(controller.status, .ready)
        XCTAssertEqual(attempts.value, 3)
    }

    func testResumeWaitFailsWhenServerReportsFailure() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlayerMockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let client = LumaBadgerAPIClient(
            configuration: APIConfiguration(baseURL: URL(string: "http://127.0.0.1:8080")!),
            session: session
        )
        let statusAttempts = LockedAttempts()

        PlayerMockURLProtocol.handler = { request in
            let url = request.url!
            let body: String
            if url.path.hasSuffix("/playback/session") {
                body = """
                {"mode":"hls","session_id":"session-1",\
                "playlist_url":"http://127.0.0.1:8080/v/stream.m3u8",\
                "video_encoder":"h264_videotoolbox","remux":false,"audio_only":false,\
                "start_seconds":0,"duration_seconds":600,"resume_position_seconds":132,\
                "subtitle_tracks":[]}
                """
            } else if url.path.hasPrefix("/api/v1/playback/") {
                if statusAttempts.increment() == 1 {
                    body = """
                    {"session_id":"session-1","state":"starting","start_seconds":0,\
                    "produced_seconds":0.0,"target_duration":4,"endlist":false,\
                    "expires_in_seconds":10.0,"error":null}
                    """
                } else {
                    body = """
                    {"session_id":"session-1","state":"failed","start_seconds":0,\
                    "produced_seconds":0.0,"target_duration":4,"endlist":false,\
                    "expires_in_seconds":10.0,"error":"Encoder crashed"}
                    """
                }
            } else if url.path.contains("/media/") {
                body = #"{"format_name":"matroska","duration_seconds":600,"streams":[]}"#
            } else {
                body = #"{"items":[]}"#
            }
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(body.utf8))
        }

        let controller = PlaybackController(mediaID: "media-1", title: "Clip", client: client)
        await controller.prepare()
        XCTAssertEqual(controller.suggestedStart, 132)

        await controller.resumePlayback()

        XCTAssertNil(controller.resumePreparation)
        guard case let .failed(message) = controller.status else {
            return XCTFail("Expected resume wait to fail")
        }
        XCTAssertEqual(message, "Encoder crashed")
    }

    func testResumeWaitRebuildsOnceThenFailsOnSecondExpiry() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlayerMockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let client = LumaBadgerAPIClient(
            configuration: APIConfiguration(baseURL: URL(string: "http://127.0.0.1:8080")!),
            session: session
        )

        PlayerMockURLProtocol.handler = { request in
            let url = request.url!
            if url.path.hasPrefix("/api/v1/playback/") && !url.path.hasSuffix("/playback/session") {
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: 404,
                    httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"]
                )!
                return (
                    response,
                    Data(#"{"error":{"code":"not_found","message":"Session not found","details":null}}"#.utf8)
                )
            }
            let body: String
            if url.path.hasSuffix("/playback/session") {
                body = """
                {"mode":"hls","session_id":"session-1",\
                "playlist_url":"http://127.0.0.1:8080/v/stream.m3u8",\
                "video_encoder":"h264_videotoolbox","remux":false,"audio_only":false,\
                "start_seconds":0,"duration_seconds":600,"resume_position_seconds":132,\
                "subtitle_tracks":[]}
                """
            } else if url.path.contains("/media/") {
                body = #"{"format_name":"matroska","duration_seconds":600,"streams":[]}"#
            } else {
                body = #"{"items":[]}"#
            }
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(body.utf8))
        }

        let controller = PlaybackController(mediaID: "media-1", title: "Clip", client: client)
        await controller.prepare()
        XCTAssertEqual(controller.suggestedStart, 132)

        await controller.resumePlayback()

        XCTAssertNil(controller.resumePreparation)
        guard case let .failed(message) = controller.status else {
            return XCTFail("Expected the rebuilt session's expiry to fail the wait")
        }
        XCTAssertEqual(message, "The playback session expired. Try again.")
    }

    func testPrepareFailsWhenInitialSessionStatusFailed() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlayerMockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let client = LumaBadgerAPIClient(
            configuration: APIConfiguration(baseURL: URL(string: "http://127.0.0.1:8080")!),
            session: session
        )
        let createAttempts = LockedAttempts()

        PlayerMockURLProtocol.handler = { request in
            let url = request.url!
            if request.httpMethod == "DELETE" {
                return (
                    HTTPURLResponse(url: url, statusCode: 204, httpVersion: nil, headerFields: nil)!,
                    Data()
                )
            }
            let body: String
            if url.path.hasSuffix("/playback/session") {
                let attempt = createAttempts.increment()
                let sessionID = "session-\(attempt)"
                body = """
                {"mode":"hls","session_id":"\(sessionID)",\
                "playlist_url":"http://127.0.0.1:8080/v/stream.m3u8",\
                "video_encoder":"h264_videotoolbox","remux":false,"audio_only":false,\
                "start_seconds":0,"duration_seconds":600,"resume_position_seconds":0,\
                "subtitle_tracks":[]}
                """
            } else if url.path.hasPrefix("/api/v1/playback/") {
                if url.path.hasSuffix("session-1") {
                    body = """
                    {"session_id":"session-1","state":"failed","start_seconds":0,\
                    "produced_seconds":0.0,"target_duration":4,"endlist":false,\
                    "expires_in_seconds":10.0,"error":"Encoder crashed"}
                    """
                } else {
                    body = """
                    {"session_id":"session-2","state":"completed","start_seconds":0,\
                    "produced_seconds":0.0,"target_duration":4,"endlist":true,\
                    "expires_in_seconds":10.0,"error":null}
                    """
                }
            } else if url.path.contains("/media/") {
                body = #"{"format_name":"matroska","duration_seconds":600,"streams":[]}"#
            } else {
                body = #"{"items":[]}"#
            }
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(body.utf8))
        }

        let controller = PlaybackController(mediaID: "media-1", title: "Clip", client: client)
        await controller.prepare()

        guard case let .failed(message) = controller.status else {
            return XCTFail("Expected the initial transcode failure to surface")
        }
        XCTAssertEqual(message, "Encoder crashed")

        await controller.retry()

        XCTAssertEqual(controller.status, .ready)
        XCTAssertEqual(createAttempts.value, 2)
    }

    func testPrepareSurfacesInitialTranscoding502() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlayerMockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let client = LumaBadgerAPIClient(
            configuration: APIConfiguration(baseURL: URL(string: "http://127.0.0.1:8080")!),
            session: session
        )

        PlayerMockURLProtocol.handler = { request in
            let url = request.url!
            if url.path.hasPrefix("/api/v1/playback/") && !url.path.hasSuffix("/playback/session") {
                return (
                    HTTPURLResponse(url: url, statusCode: 502, httpVersion: nil, headerFields: nil)!,
                    Data("upstream unavailable".utf8)
                )
            }
            let body: String
            if url.path.hasSuffix("/playback/session") {
                body = """
                {"mode":"hls","session_id":"session-1",\
                "playlist_url":"http://127.0.0.1:8080/v/stream.m3u8",\
                "video_encoder":"h264_videotoolbox","remux":false,"audio_only":false,\
                "start_seconds":0,"duration_seconds":600,"resume_position_seconds":0,\
                "subtitle_tracks":[]}
                """
            } else if url.path.contains("/media/") {
                body = #"{"format_name":"matroska","duration_seconds":600,"streams":[]}"#
            } else {
                body = #"{"items":[]}"#
            }
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(body.utf8))
        }

        let controller = PlaybackController(mediaID: "media-1", title: "Clip", client: client)
        await controller.prepare()

        guard case let .failed(message) = controller.status else {
            return XCTFail("Expected the initial transcoding failure to surface")
        }
        XCTAssertEqual(
            message,
            "The server could not transcode this stream. Try again later."
        )
    }

    func testPausePollsHLSSessionStatusToKeepSessionAlive() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlayerMockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let client = LumaBadgerAPIClient(
            configuration: APIConfiguration(baseURL: URL(string: "http://127.0.0.1:8080")!),
            session: session
        )
        let statusRequested = expectation(description: "Paused session status polled")
        statusRequested.assertForOverFulfill = false

        PlayerMockURLProtocol.handler = { request in
            let url = request.url!
            if request.httpMethod == "DELETE" {
                return (
                    HTTPURLResponse(url: url, statusCode: 204, httpVersion: nil, headerFields: nil)!,
                    Data()
                )
            }
            if url.path.hasPrefix("/api/v1/playback/") && !url.path.hasSuffix("/playback/session") {
                statusRequested.fulfill()
                let body = """
                {"session_id":"session-1","state":"transcoding","start_seconds":0,\
                "produced_seconds":12.0,"target_duration":4,"endlist":false,\
                "expires_in_seconds":20.0,"error":null}
                """
                let response = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"]
                )!
                return (response, Data(body.utf8))
            }
            let body: String
            if url.path.hasSuffix("/playback/session") {
                body = """
                {"mode":"hls","session_id":"session-1",\
                "playlist_url":"http://127.0.0.1:8080/v/stream.m3u8",\
                "video_encoder":"h264_videotoolbox","remux":false,"audio_only":false,\
                "start_seconds":0,"duration_seconds":600,"resume_position_seconds":0,\
                "subtitle_tracks":[]}
                """
            } else if url.path.contains("/media/") {
                body = #"{"format_name":"matroska","duration_seconds":600,"streams":[]}"#
            } else {
                body = #"{"items":[]}"#
            }
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(body.utf8))
        }

        let controller = PlaybackController(mediaID: "media-1", title: "Clip", client: client)
        await controller.prepare()
        XCTAssertEqual(controller.status, .ready)

        controller.pause()
        await fulfillment(of: [statusRequested], timeout: 2)
        controller.finish()
        XCTAssertNil(controller.resumePreparation)
    }

    func testPrepareSurfacesForbiddenPrivacyDenialMessage() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlayerMockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let client = LumaBadgerAPIClient(
            configuration: APIConfiguration(baseURL: URL(string: "http://127.0.0.1:8080")!),
            session: session
        )

        PlayerMockURLProtocol.handler = { request in
            let url = request.url!
            if url.path.hasSuffix("/playback/session") {
                return (
                    HTTPURLResponse(url: url, statusCode: 403, httpVersion: nil, headerFields: nil)!,
                    Data("""
                    {"error":{"code":"permission_denied",\
                    "message":"lumabadger-server cannot read /Users/jesse/Movies because macOS \
                    denied access. Grant Full Disk Access to lumabadger-server and try again.",\
                    "details":null}}
                    """.utf8)
                )
            }
            let body = #"{"items":[]}"#
            return (
                HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: nil,
                    headerFields: ["Content-Type": "application/json"]
                )!,
                Data(body.utf8)
            )
        }

        let controller = PlaybackController(mediaID: "media-1", title: "Clip", client: client)
        await controller.prepare()

        guard case let .failed(message) = controller.status else {
            return XCTFail("Expected the privacy denial to surface")
        }
        XCTAssertEqual(
            message,
            "lumabadger-server cannot read /Users/jesse/Movies because macOS denied access. "
                + "Grant Full Disk Access to lumabadger-server and try again."
        )
    }

    func testPrepareSurfacesEncoderStderrDetailFromFailedSession() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlayerMockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let client = LumaBadgerAPIClient(
            configuration: APIConfiguration(baseURL: URL(string: "http://127.0.0.1:8080")!),
            session: session
        )

        PlayerMockURLProtocol.handler = { request in
            let url = request.url!
            let body: String
            if url.path.hasSuffix("/playback/session") {
                body = """
                {"mode":"hls","session_id":"session-1",\
                "playlist_url":"http://127.0.0.1:8080/v/stream.m3u8",\
                "video_encoder":"h264_videotoolbox","remux":false,"audio_only":false,\
                "start_seconds":0,"duration_seconds":600,"resume_position_seconds":0,\
                "subtitle_tracks":[]}
                """
            } else if url.path.hasPrefix("/api/v1/playback/") {
                body = """
                {"session_id":"session-1","state":"failed","start_seconds":0,\
                "produced_seconds":0.0,"target_duration":4,"endlist":false,\
                "expires_in_seconds":10.0,\
                "error":"Encoder crashed\\nffmpeg stderr: Conversion failed\\n"}
                """
            } else if url.path.contains("/media/") {
                body = #"{"format_name":"matroska","duration_seconds":600,"streams":[]}"#
            } else {
                body = #"{"items":[]}"#
            }
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(body.utf8))
        }

        let controller = PlaybackController(mediaID: "media-1", title: "Clip", client: client)
        await controller.prepare()

        guard case let .failed(message) = controller.status else {
            return XCTFail("Expected the encoder failure to surface")
        }
        XCTAssertEqual(
            message,
            "Encoder crashed\nffmpeg stderr: Conversion failed"
        )
    }

    func testEncoderFailureDetailTrimsAndCapsLongOutput() {
        XCTAssertNil(PlaybackController.encoderFailureDetail(nil))
        XCTAssertNil(PlaybackController.encoderFailureDetail("   \n  "))
        XCTAssertEqual(
            PlaybackController.encoderFailureDetail("  Encoder crashed \n"),
            "Encoder crashed"
        )

        let long = String(repeating: "a", count: 5_000)
        let capped = PlaybackController.encoderFailureDetail(long)
        XCTAssertEqual(
            capped?.count,
            PlaybackController.maxEncoderFailureDetailCharacters + 1
        )
        XCTAssertTrue(capped?.hasSuffix("…") == true)
    }
}

final class ResumeStartTests: XCTestCase {
    @MainActor
    func testPlayBeforeStartDoesNotResumeWithoutConsent() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlayerMockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let client = LumaBadgerAPIClient(
            configuration: APIConfiguration(baseURL: URL(string: "http://127.0.0.1:8080")!),
            session: session
        )

        PlayerMockURLProtocol.handler = { request in
            let url = request.url!
            let body: String
            if url.path.hasSuffix("/playback/session") {
                body = """
                {"mode":"hls","session_id":"session-1",\
                "playlist_url":"http://127.0.0.1:8080/v/stream.m3u8",\
                "video_encoder":"h264_videotoolbox","remux":false,"audio_only":false,\
                "start_seconds":0,"duration_seconds":600,"resume_position_seconds":132,\
                "subtitle_tracks":[]}
                """
            } else if url.path.contains("/media/") {
                body = #"{"format_name":"matroska","duration_seconds":600,"streams":[]}"#
            } else {
                body = #"{"items":[]}"#
            }
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(body.utf8))
        }

        let controller = PlaybackController(mediaID: "media-1", title: "Clip", client: client)
        await controller.prepare()

        XCTAssertEqual(controller.status, .ready)
        XCTAssertEqual(controller.suggestedStart, 132)

        controller.play()

        XCTAssertEqual(controller.currentTime, 0, accuracy: 0.001)
    }

    @MainActor
    func testStartClearsExpiredResumeMessage() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlayerMockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let client = LumaBadgerAPIClient(
            configuration: APIConfiguration(baseURL: URL(string: "http://127.0.0.1:8080")!),
            session: session
        )

        PlayerMockURLProtocol.handler = { request in
            let url = request.url!
            let body: String
            if url.path.hasSuffix("/playback/session") {
                body = """
                {"mode":"hls","session_id":"session-1",\
                "playlist_url":"http://127.0.0.1:8080/v/stream.m3u8",\
                "video_encoder":"h264_videotoolbox","remux":false,"audio_only":false,\
                "start_seconds":0,"duration_seconds":600,"resume_position_seconds":132,\
                "subtitle_tracks":[]}
                """
            } else if url.path.contains("/media/") {
                body = #"{"format_name":"matroska","duration_seconds":600,"streams":[]}"#
            } else {
                body = #"{"items":[]}"#
            }
            let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: nil,
                headerFields: ["Content-Type": "application/json"]
            )!
            return (response, Data(body.utf8))
        }

        let controller = PlaybackController(mediaID: "media-1", title: "Clip", client: client)
        controller.resumeWaitDeadline = 0
        await controller.prepare()
        XCTAssertEqual(controller.suggestedStart, 132)

        await controller.resumePlayback()
        XCTAssertNotNil(controller.resumeWaitMessage)
        XCTAssertNil(controller.resumePreparation)

        controller.start(from: 0)

        XCTAssertNil(controller.resumeWaitMessage)
    }
}

private final class LockedAttempts: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    var value: Int {
        lock.lock()
        defer { lock.unlock() }
        return count
    }

    func increment() -> Int {
        lock.lock()
        defer { lock.unlock() }
        count += 1
        return count
    }
}

private final class PlayerMockURLProtocol: URLProtocol {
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

final class WebVTTParserTests: XCTestCase {
    private let sample = """
    WEBVTT

    NOTE This header is ignored

    1
    00:00:01.000 --> 00:00:04.000 align:start
    Hello <i>world</i>

    00:00:05.500 --> 00:00:08.000
    Second line
    with two rows
    """

    func testParsesCueTimingAndStripsTags() throws {
        let cues = try WebVTTParser.parse(sample)
        XCTAssertEqual(cues.count, 2)
        XCTAssertEqual(cues[0].start, 1.0, accuracy: 0.001)
        XCTAssertEqual(cues[0].end, 4.0, accuracy: 0.001)
        XCTAssertEqual(cues[0].text, "Hello world")
        XCTAssertEqual(cues[1].start, 5.5, accuracy: 0.001)
        XCTAssertEqual(cues[1].text, "Second line\nwith two rows")
        XCTAssertTrue(cues[0].contains(2))
        XCTAssertFalse(cues[0].contains(4))
    }

    func testSupportsCommaDecimalsAndShortTimestamps() throws {
        let document = """
        WEBVTT

        01:02,250 --> 01:03,000
        Short form
        """
        let cues = try WebVTTParser.parse(document)
        XCTAssertEqual(cues.first?.start ?? 0, 62.25, accuracy: 0.001)
    }

    func testEmptyDocumentThrows() {
        XCTAssertThrowsError(try WebVTTParser.parse("WEBVTT\n\nNOTE nothing here\n"))
    }
}
