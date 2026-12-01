import XCTest
import OpenVideoCore
import OpenVideoNetwork
import OpenVideoPlayer

@MainActor
final class SubtitleSelectionTests: XCTestCase {
    private func track(_ id: String) -> SubtitleTrack {
        SubtitleTrack(
            id: id,
            label: id.uppercased(),
            language: nil,
            url: URL(string: "http://127.0.0.1:8080/sub/\(id).vtt")!
        )
    }

    func testTurningOffClearsTheSelection() {
        let tracks = [track("en"), track("fr")]
        XCTAssertNil(
            SubtitleSelection.nextSelection(current: "en", preferred: "en", tracks: tracks)
        )
    }

    func testTurningOnRestoresThePreferredTrack() {
        let tracks = [track("en"), track("fr")]
        XCTAssertEqual(
            SubtitleSelection.nextSelection(current: nil, preferred: "fr", tracks: tracks),
            "fr"
        )
    }

    func testTurningOnFallsBackToFirstTrackWhenPreferenceIsGone() {
        let tracks = [track("en"), track("fr")]
        XCTAssertEqual(
            SubtitleSelection.nextSelection(current: nil, preferred: "de", tracks: tracks),
            "en"
        )
    }

    func testTurningOnWithoutTracksStaysOff() {
        XCTAssertNil(
            SubtitleSelection.nextSelection(current: nil, preferred: "en", tracks: [])
        )
    }

    func testToggleWithoutTracksDoesNotSelectAnything() async {
        let configuration = APIConfiguration(baseURL: URL(string: "http://127.0.0.1:8080")!)
        let controller = PlaybackController(
            mediaID: "media-1",
            title: "Clip",
            client: OpenVideoAPIClient(configuration: configuration)
        )

        await controller.toggleSubtitles()

        XCTAssertFalse(controller.isSubtitlesEnabled)
        XCTAssertNil(controller.selectedSubtitleID)
        XCTAssertTrue(controller.cues.isEmpty)
        XCTAssertNil(controller.subtitleError)
    }

    @MainActor
    func testSelectingOffClearsCaptionState() async {
        let configuration = APIConfiguration(baseURL: URL(string: "http://127.0.0.1:8080")!)
        let controller = PlaybackController(
            mediaID: "media-1",
            title: "Clip",
            client: OpenVideoAPIClient(configuration: configuration)
        )

        await controller.selectSubtitle(nil)

        XCTAssertFalse(controller.isSubtitlesEnabled)
        XCTAssertNil(controller.selectedSubtitleID)
        XCTAssertTrue(controller.cues.isEmpty)
    }

    func testUnavailableMessageExplainsAServerSessionMismatch() {
        XCTAssertEqual(
            SubtitleAvailability.unavailableMessage(reportedCount: 2),
            "Your server reports 2 subtitle tracks, but this playback session did not include them."
        )
        XCTAssertEqual(
            SubtitleAvailability.unavailableMessage(reportedCount: 1),
            "Your server reports 1 subtitle track, but this playback session did not include them."
        )
    }

    func testUnavailableMessageFallsBackWhenNothingIsReported() {
        XCTAssertEqual(
            SubtitleAvailability.unavailableMessage(reportedCount: nil),
            "No subtitles available for this video."
        )
        XCTAssertEqual(
            SubtitleAvailability.unavailableMessage(reportedCount: 0),
            "No subtitles available for this video."
        )
    }
}
