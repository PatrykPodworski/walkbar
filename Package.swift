// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "WalkingPad",
    platforms: [.macOS(.v13)],
    targets: [
        .target(name: "WalkingPadCore"),
        .executableTarget(name: "WalkingPad", dependencies: ["WalkingPadCore"]),
        .testTarget(
            name: "WalkingPadCoreTests",
            dependencies: ["WalkingPadCore"],
            resources: [.copy("Golden")]
        ),
    ]
)
