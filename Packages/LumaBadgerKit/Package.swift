// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "LumaBadgerKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "LumaBadgerCore", targets: ["LumaBadgerCore"]),
        .library(name: "LumaBadgerNetwork", targets: ["LumaBadgerNetwork"]),
        .library(name: "LumaBadgerStorage", targets: ["LumaBadgerStorage"]),
        .library(name: "LumaBadgerPlayer", targets: ["LumaBadgerPlayer"]),
        .library(name: "LumaBadgerUI", targets: ["LumaBadgerUI"])
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0")
    ],
    targets: [
        .target(
            name: "LumaBadgerCore"
        ),
        .target(
            name: "LumaBadgerNetwork",
            dependencies: ["LumaBadgerCore"]
        ),
        .target(
            name: "LumaBadgerStorage",
            dependencies: [
                "LumaBadgerCore",
                "LumaBadgerNetwork",
                .product(name: "GRDB", package: "GRDB.swift")
            ]
        ),
        .target(
            name: "LumaBadgerPlayer",
            dependencies: ["LumaBadgerCore", "LumaBadgerNetwork"]
        ),
        .target(
            name: "LumaBadgerUI",
            dependencies: [
                "LumaBadgerCore",
                "LumaBadgerNetwork",
                "LumaBadgerStorage",
                "LumaBadgerPlayer"
            ]
        ),
        .testTarget(
            name: "LumaBadgerCoreTests",
            dependencies: ["LumaBadgerCore"]
        ),
        .testTarget(
            name: "LumaBadgerNetworkTests",
            dependencies: ["LumaBadgerNetwork", "LumaBadgerCore"]
        ),
        .testTarget(
            name: "LumaBadgerStorageTests",
            dependencies: ["LumaBadgerStorage", "LumaBadgerCore"]
        ),
        .testTarget(
            name: "LumaBadgerPlayerTests",
            dependencies: ["LumaBadgerPlayer", "LumaBadgerCore", "LumaBadgerNetwork"]
        ),
        .testTarget(
            name: "LumaBadgerUITests",
            dependencies: ["LumaBadgerUI", "LumaBadgerCore", "LumaBadgerStorage"]
        )
    ]
)
