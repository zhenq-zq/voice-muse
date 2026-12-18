// swift-tools-version: 5.9
// Build through scripts/build.sh and scripts/test.sh (see scripts/env.sh).
import PackageDescription

let package = Package(
    name: "VoiceMuse",
    platforms: [.macOS("26.0")],
    targets: [
        .target(name: "VoiceMuseCore"),
        .executableTarget(name: "VoiceMuse", dependencies: ["VoiceMuseCore"]),
        .testTarget(name: "VoiceMuseCoreTests", dependencies: ["VoiceMuseCore"]),
    ]
)
