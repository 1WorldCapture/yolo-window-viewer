// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WindowLens",
    platforms: [.macOS("14.4")],
    targets: [
        .executableTarget(name: "WindowLens"),
        .testTarget(name: "WindowLensTests", dependencies: ["WindowLens"])
    ]
)
