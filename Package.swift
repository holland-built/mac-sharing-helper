// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "MacSharingHelper",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "HelperCore"),
        .executableTarget(name: "MacSharingHelper", dependencies: ["HelperCore"]),
        .testTarget(name: "HelperCoreTests", dependencies: ["HelperCore"], resources: [.copy("Fixtures")]),
    ]
)
