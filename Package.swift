// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "InstantReplay",
    platforms: [.macOS(.v26)],
    targets: [
        .target(name: "CPty"),
        .target(name: "ReplayCore"),
        .executableTarget(name: "replay", dependencies: ["ReplayCore", "CPty"]),
        .executableTarget(name: "InstantReplay", dependencies: ["ReplayCore", "CPty"]),
        .testTarget(name: "ReplayCoreTests", dependencies: ["ReplayCore"]),
    ],
    swiftLanguageModes: [.v5]
)
