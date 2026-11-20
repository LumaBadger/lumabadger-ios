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
