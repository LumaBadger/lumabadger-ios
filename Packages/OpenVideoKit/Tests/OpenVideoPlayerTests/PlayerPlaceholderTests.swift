import XCTest
import AVFoundation
import OpenVideoCore
import OpenVideoNetwork
@testable import OpenVideoPlayer

@MainActor
final class PlaybackControllerTests: XCTestCase {
    private func makeController(quality: String? = nil) -> PlaybackController {
        let configuration = APIConfiguration(baseURL: URL(string: "http://127.0.0.1:8080")!)
        let client = OpenVideoAPIClient(configuration: configuration)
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
        let client = OpenVideoAPIClient(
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
}

final class ResumeStartTests: XCTestCase {
    @MainActor
    func testPlayBeforeStartDoesNotResumeWithoutConsent() async {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [PlayerMockURLProtocol.self]
        let session = URLSession(configuration: configuration)
        let client = OpenVideoAPIClient(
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
