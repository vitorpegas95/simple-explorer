// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SimpleExplorer",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "SimpleExplorer"),
        .testTarget(name: "SimpleExplorerTests", dependencies: ["SimpleExplorer"]),
    ],
    swiftLanguageModes: [.v5]
)
