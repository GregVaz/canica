import Foundation
import Testing
import CanicaCore
@testable import Canica

@Suite struct LocalizationTests {
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    private func strings(_ language: String) throws -> [String: String] {
        let url = Self.root.appendingPathComponent("Resources/\(language).lproj/Localizable.strings")
        let table = try #require(NSDictionary(contentsOf: url) as? [String: String], "\(url.path) must be a strings file")
        return table
    }

    private func sources() throws -> [(path: String, text: String)] {
        let folder = Self.root.appendingPathComponent("Sources/Canica")
        let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
        return try files.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
            .map { ($0.lastPathComponent, try String(contentsOf: $0, encoding: .utf8)) }
    }

    private func placeholders(_ text: String) -> [String] {
        text.matches(of: /%(?:\d+\$)?[@dsf]/).map { String($0.output) }.sorted()
    }

    @Test func bothLanguagesHaveTheSameKeys() throws {
        let english = Set(try strings("en").keys)
        let spanish = Set(try strings("es").keys)
        #expect(english.subtracting(spanish).sorted() == [], "missing in Spanish")
        #expect(spanish.subtracting(english).sorted() == [], "missing in English")
    }

    @Test func englishTextIsItsOwnKeyAndSpanishIsNeverEmpty() throws {
        for (key, value) in try strings("en") { #expect(value == key, "English text of \"\(key)\"") }
        for (key, value) in try strings("es") { #expect(!value.isEmpty, "Spanish text of \"\(key)\"") }
    }

    @Test func translationsKeepTheFormatPlaceholders() throws {
        let spanish = try strings("es")
        for key in try strings("en").keys {
            #expect(placeholders(key) == placeholders(spanish[key] ?? ""), "placeholders of \"\(key)\"")
        }
    }

    /// Text that the views and the menu look up, found in the source: literals given to the calls
    /// that localize, plus what the catalog produces at run time.
    private func lookedUpKeys() throws -> Set<String> {
        var keys = Set<String>()
        let literal = /(?:Text|Button|Toggle|Label|localized|\.key|\.accessibilityLabel|\.help)\("((?:[^"\\]|\\.)*)"/
        let heading = /title: "((?:[^"\\]|\\.)*)"/
        for (path, text) in try sources() {
            for match in text.matches(of: literal) { keys.insert(String(match.output.1)) }
            if path == "ActionCatalog.swift" {
                for match in text.matches(of: heading) { keys.insert(String(match.output.1)) }
            }
        }
        for control in Control.allCases { keys.insert(ActionCatalog.title(for: control)) }
        return keys.filter { !$0.contains("\\(") }
    }

    @Test func everyTextTheViewsLookUpIsTranslated() throws {
        let english = Set(try strings("en").keys)
        let missing = try lookedUpKeys().subtracting(english).sorted()
        #expect(missing == [])
    }

    @Test func noTranslationIsLeftUnused() throws {
        let english = Set(try strings("en").keys)
        let unused = english.subtracting(try lookedUpKeys()).sorted()
        #expect(unused == [])
    }

    @Test func theCatalogTitlesAreAllTranslated() throws {
        let english = Set(try strings("en").keys)
        var titles = ActionCatalog.groups.compactMap(\.title)
        for group in ActionCatalog.groups {
            for action in group.actions {
                if case .key(let key) = ActionCatalog.listTitle(for: action) { titles.append(key) }
            }
        }
        titles.append("Nothing assigned")
        #expect(Set(titles).subtracting(english).sorted() == [])
    }

    /// `Text(someString)` looks nothing up. Every `Text` in the views is a literal, a
    /// `LocalizedStringKey`, a `LocalizedTitle` or is explicitly verbatim.
    @Test func noViewPassesAPlainStringToText() throws {
        let allowed = /Text\((?:"|verbatim:|LocalizedStringKey\(|title\)|ActionCatalog\.labelTitle\(|_ title|\) \{|\.init)/
        for (path, text) in try sources() {
            for line in text.split(separator: "\n") where line.contains("Text(") && !line.contains("accessibilityLabel(Text") {
                #expect(line.contains(allowed) || line.contains("-> Text") || line.contains("extension Text"),
                        "\(path): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
    }
}
