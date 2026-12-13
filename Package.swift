// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "capture",
    platforms: [.macOS(.v26)],
    targets: [
        .executableTarget(
            name: "capture",
            path: "Sources/capture",
            swiftSettings: [.unsafeFlags(["-Osize"])]
        )
    ]
)
