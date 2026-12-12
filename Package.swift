// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "capture",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "capture",
            path: "Sources/capture",
            swiftSettings: [.unsafeFlags(["-Osize"])]
        )
    ]
)
