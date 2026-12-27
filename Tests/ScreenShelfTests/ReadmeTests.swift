import Foundation
import Testing
@testable import ScreenShelf

/// Promises in README that are easy to forget about when the code changes.
@Suite struct ReadmeTests {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// The number of tests changes with almost every commit.
    @Test func noNumberOfTests() throws {
        let readme = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
        #expect(!readme.contains(#/(?i)\d+\+?\s+(?:unit\s+)?tests\b/#))
    }

    @Test func uninstallListsEverythingTheAppKeeps() throws {
        let readme = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
        let start = try #require(readme.range(of: "## Uninstall")).upperBound
        let rest = readme[start...]
        let section = String(rest[..<(rest.range(of: "\n## ")?.lowerBound ?? rest.endIndex)])
        let info = try #require(NSDictionary(contentsOf: root.appendingPathComponent("Support/Info.plist")))
        let id = try #require(info["CFBundleIdentifier"] as? String)
        for place in ["Application Support/ScreenShelf", "Caches/\(id)", "HTTPStorages/\(id)", "Preferences/\(id).plist"] {
            #expect(section.contains("~/Library/\(place)"), "\(place)")
        }
        // macOS keeps saving screenshots to the folder picked in ScreenShelf.
        for key in ["location", "location-screenshot", "location-screenrecording"] {
            #expect(section.contains("defaults delete \(ScreencaptureSettings.domain) \(key)"), "\(key)")
        }
    }
}
