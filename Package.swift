// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "recording-for-mac",
    platforms: [.macOS(.v15)],
    targets: [
        .target(
            name: "AudioTap",
            cSettings: [.unsafeFlags(["-fobjc-arc"])],
            linkerSettings: [.linkedFramework("CoreAudio"), .linkedFramework("AudioToolbox")]
        ),
        .executableTarget(name: "GCap", dependencies: ["AudioTap"], swiftSettings: [.swiftLanguageMode(.v5)]),
    ]
)
