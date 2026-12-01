// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Walkbar",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "WalkbarCore"),
        .executableTarget(name: "Walkbar", dependencies: ["WalkbarCore"]),
        .testTarget(
            name: "WalkbarCoreTests",
            dependencies: ["WalkbarCore"],
            resources: [.copy("Golden")]
        ),
    ]
)
