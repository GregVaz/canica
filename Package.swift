// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Canica",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "CanicaCore"),
        .executableTarget(name: "Canica", dependencies: ["CanicaCore"]),
        .testTarget(name: "CanicaCoreTests", dependencies: ["CanicaCore"]),
        .testTarget(name: "CanicaTests", dependencies: ["Canica", "CanicaCore"]),
    ]
)
