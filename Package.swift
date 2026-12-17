// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Canica",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "CanicaCore"),
        .testTarget(name: "CanicaCoreTests", dependencies: ["CanicaCore"]),
    ]
)
