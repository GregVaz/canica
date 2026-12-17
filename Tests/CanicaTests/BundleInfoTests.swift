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
}
