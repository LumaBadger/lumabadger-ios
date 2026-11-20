import XCTest
@testable import OpenVideoCore

final class ResumePolicyTests: XCTestCase {
    func testShortProgressRestarts() {
        XCTAssertEqual(ResumePolicy.decision(position: 0, duration: 600), .restart)
        XCTAssertEqual(ResumePolicy.decision(position: 29.9, duration: 600), .restart)
    }

    func testMidProgressOffersResume() {
        XCTAssertEqual(ResumePolicy.decision(position: 30, duration: 600), .resume(at: 30))
        XCTAssertEqual(ResumePolicy.decision(position: 540, duration: 600), .resume(at: 540))
    }

    func testNinetyPercentIsComplete() {
        XCTAssertEqual(ResumePolicy.decision(position: 540, duration: 600), .resume(at: 540))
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
    func testPortraitAndLandscapeOrientation() {
        let portrait = MediaItem(id: "1", name: "Clip", path: "/Clip", kind: .video, width: 1080, height: 1920)
        XCTAssertEqual(portrait.orientation, .portrait)
        XCTAssertEqual(portrait.displayAspectRatio ?? 0, 0.5625, accuracy: 0.0001)

        let landscape = MediaItem(id: "2", name: "Film", path: "/Film", kind: .video, width: 1920, height: 1080)
        XCTAssertEqual(landscape.orientation, .landscape)

        let square = MediaItem(id: "3", name: "Square", path: "/Square", kind: .video, width: 1000, height: 1000)
        XCTAssertEqual(square.orientation, .square)
    }

    func testRotationSwapsEffectiveOrientation() {
        let rotated = MediaItem(
            id: "4",
            name: "Phone Video",
            path: "/Phone",
            kind: .video,
            width: 1920,
            height: 1080,
            rotationDegrees: 90
        )
        XCTAssertEqual(rotated.orientation, .portrait)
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

final class HistoryEntryTests: XCTestCase {
    func testProgressAndCompletion() {
        let entry = HistoryEntry(
            mediaID: "m1",
            name: "Movie",
            kind: .video,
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
            positionSeconds: 590,
            durationSeconds: 600,
            updatedAt: Date()
        )
        XCTAssertTrue(finished.isCompleted)
    }
}
