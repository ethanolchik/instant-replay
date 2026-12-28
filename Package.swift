// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "InstantReplay",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "ReplayCore"),
        .testTarget(name: "ReplayCoreTests", dependencies: ["ReplayCore"]),
    ],
    swiftLanguageModes: [.v5]
)
