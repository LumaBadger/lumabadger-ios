import XCTest
@testable import LumaBadgerUI

final class ThirdPartyNoticesTests: XCTestCase {
    func testDisplaysEntireLicenseWithoutContributorInstructions() throws {
        let root = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("../../../..")
        let url = root.appendingPathComponent("THIRD_PARTY_NOTICES.md")
        let markdown = try String(contentsOf: url, encoding: .utf8)
        let license = try XCTUnwrap(markdown.components(separatedBy: "```").dropFirst().first)
        XCTAssertTrue(license.contains("Permission is hereby granted"))
        let text = try XCTUnwrap(ThirdPartyNotices.load(from: url))
        XCTAssertTrue(text.contains("GRDB.swift"))
        XCTAssertTrue(text.contains(license))
        XCTAssertTrue(text.contains("Apple Frameworks"))
        XCTAssertFalse(text.contains("Updating This File"))
        XCTAssertFalse(text.contains("```"))
    }

    func testMissingResource() {
        XCTAssertNil(ThirdPartyNotices.load(from: nil))
    }
}
