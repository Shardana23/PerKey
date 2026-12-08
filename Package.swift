// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "PerKey",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "PerKey", targets: ["PerKey"]),
        .library(name: "PerKeyCore", targets: ["PerKeyCore"]),
    ],
    targets: [
        .target(
            name: "PerKeyCore",
            path: "Sources/PerKeyCore"
        ),
        .executableTarget(
            name: "PerKey",
            dependencies: ["PerKeyCore"],
            path: "Sources/PerKey"
        ),
        .testTarget(
            name: "PerKeyCoreTests",
            dependencies: ["PerKeyCore"],
            path: "Tests/PerKeyCoreTests"
        ),
    ],
    swiftLanguageVersions: [.v5]
)
