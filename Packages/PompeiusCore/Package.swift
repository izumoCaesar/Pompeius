// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "PompeiusCore",
    platforms: [
        .iOS(.v17),
        .macOS(.v14)
    ],
    products: [
        .library(
            name: "PompeiusCore",
            targets: ["PompeiusCore"]
        )
    ],
    targets: [
        .target(
            name: "PompeiusCore",
            path: "Sources/PompeiusCore"
        ),
        .testTarget(
            name: "PompeiusCoreTests",
            dependencies: ["PompeiusCore"],
            path: "Tests/PompeiusCoreTests"
        )
    ]
)
