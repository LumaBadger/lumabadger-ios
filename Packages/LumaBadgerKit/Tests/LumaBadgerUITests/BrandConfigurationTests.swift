import XCTest
import LumaBadgerUI

final class BrandConfigurationTests: XCTestCase {
    private var root: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .appendingPathComponent("../../../..")
    }

    func testLocalTipsMatchOneTimeProducts() throws {
        struct Fixture: Decodable {
            struct Product: Decodable {
                let productID: String
                let type: String
            }
            let products: [Product]
        }
        let data = try Data(contentsOf: root.appendingPathComponent("LumaBadger.storekit"))
        let products = try JSONDecoder().decode(Fixture.self, from: data).products
        XCTAssertEqual(products.map(\.productID).sorted(), TipProduct.allCases.map(\.rawValue).sorted())
        XCTAssertEqual(products.count, 2)
        XCTAssertTrue(products.allSatisfy { $0.type == "Consumable" })
    }

    func testXcodeAndPackageUseIdenticalPins() throws {
        func pins(_ path: String) throws -> NSArray {
            let data = try Data(contentsOf: root.appendingPathComponent(path))
            let lock = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? NSDictionary)
            return try XCTUnwrap(lock["pins"] as? NSArray)
        }
        let project = "LumaBadger.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
        XCTAssertEqual(try pins(project), try pins("Packages/LumaBadgerKit/Package.resolved"))
    }
}
