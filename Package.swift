// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "StarBar",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(name: "StarBar"),
        .testTarget(name: "StarBarTests", dependencies: ["StarBar"])
    ]
)
