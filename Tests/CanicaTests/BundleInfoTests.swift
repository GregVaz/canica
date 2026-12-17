import Foundation
import Testing

@Suite struct BundleInfoTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func info() throws -> [String: Any] {
        let url = Self.root.appendingPathComponent("Resources/Info.plist")
        return try #require(NSDictionary(contentsOf: url) as? [String: Any])
    }

    @Test func theAppAsksForRetinaResolution() throws {
        #expect(try info()["NSHighResolutionCapable"] as? Bool == true)
    }

    @Test func theDeclaredIconIsInTheResources() throws {
        let name = try #require(try info()["CFBundleIconFile"] as? String)
        let icon = Self.root.appendingPathComponent("Resources/\(name).icns")
        let size = try #require(try FileManager.default.attributesOfItem(atPath: icon.path)[.size] as? Int)
        #expect(size > 0 && size < 1_000_000)
    }
}
