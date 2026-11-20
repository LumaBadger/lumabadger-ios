import XCTest
import AVFoundation
import OpenVideoCore
import OpenVideoNetwork
import OpenVideoPlayer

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
