// swift-tools-version:6.2
import PackageDescription

let package = Package(
    name: "capture",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "capture", targets: ["capture"]),
        .library(name: "CaptureKit", type: .dynamic, targets: ["CaptureKit"]),
    ],
    targets: [
        .executableTarget(
            name: "capture",
            path: "Sources/capture",
            swiftSettings: [.unsafeFlags(["-Osize"])]
        ),
        .target(
            name: "CaptureKit",
            path: "Sources/CaptureKit",
            swiftSettings: [.unsafeFlags(["-Osize"])]
        ),
        .testTarget(name: "CaptureKitTests", dependencies: ["CaptureKit"], path: "Tests/CaptureKitTests"),
        .testTarget(name: "captureTests", dependencies: ["capture"], path: "Tests/captureTests"),
    ]
)
