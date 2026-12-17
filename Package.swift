// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Canica",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "CanicaCore"),
        // The software renderer is far too slow unoptimized for the tests that draw: optimize it in every configuration.
        .executableTarget(name: "Canica", dependencies: ["CanicaCore"],
                          swiftSettings: [.unsafeFlags(["-O"], .when(configuration: .debug))]),
        .testTarget(name: "CanicaCoreTests", dependencies: ["CanicaCore"]),
        .testTarget(name: "CanicaTests", dependencies: ["Canica", "CanicaCore"]),
    ]
)
