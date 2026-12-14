// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "OpenVideoKit",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(name: "OpenVideoCore", targets: ["OpenVideoCore"]),
        .library(name: "OpenVideoNetwork", targets: ["OpenVideoNetwork"]),
        .library(name: "OpenVideoStorage", targets: ["OpenVideoStorage"]),
        .library(name: "OpenVideoPlayer", targets: ["OpenVideoPlayer"]),
        .library(name: "OpenVideoUI", targets: ["OpenVideoUI"])
    ],
    dependencies: [
        .package(url: "https://github.com/groue/GRDB.swift.git", from: "7.0.0")
    ],
    targets: [
        .target(
            name: "OpenVideoCore"
        ),
        .target(
            name: "OpenVideoNetwork",
            dependencies: ["OpenVideoCore"]
        ),
        .target(
            name: "OpenVideoStorage",
            dependencies: [
                "OpenVideoCore",
                "OpenVideoNetwork",
                .product(name: "GRDB", package: "GRDB.swift")
            ]
        ),
        .target(
            name: "OpenVideoPlayer",
            dependencies: ["OpenVideoCore", "OpenVideoNetwork"]
        ),
        .target(
            name: "OpenVideoUI",
            dependencies: [
                "OpenVideoCore",
                "OpenVideoNetwork",
                "OpenVideoStorage",
                "OpenVideoPlayer"
            ]
        ),
        .testTarget(
            name: "OpenVideoCoreTests",
            dependencies: ["OpenVideoCore"]
        ),
        .testTarget(
            name: "OpenVideoNetworkTests",
            dependencies: ["OpenVideoNetwork", "OpenVideoCore"]
        ),
        .testTarget(
            name: "OpenVideoStorageTests",
            dependencies: ["OpenVideoStorage", "OpenVideoCore"]
        ),
        .testTarget(
            name: "OpenVideoPlayerTests",
            dependencies: ["OpenVideoPlayer", "OpenVideoCore", "OpenVideoNetwork"]
        ),
        .testTarget(
            name: "OpenVideoUITests",
            dependencies: ["OpenVideoUI", "OpenVideoCore", "OpenVideoStorage"]
        )
    ]
)
