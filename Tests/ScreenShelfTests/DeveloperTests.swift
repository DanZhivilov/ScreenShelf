import Foundation
import Testing
@testable import ScreenShelf

/// Local builds know whether they match the code. Released versions have nothing of this.
@MainActor
@Suite struct DeveloperTests {
    private let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    @Test func freshOrNot() {
        let a = String(repeating: "a", count: 64), b = String(repeating: "b", count: 64)
        #expect(Developer.compare(built: a, now: a) == .fresh)
        #expect(Developer.compare(built: a, now: b) == .outdated)
        #expect(Developer.compare(built: nil, now: a) == .outdated, "built before this check")
        #expect(Developer.compare(built: a, now: nil) == .unknown && Developer.compare(built: a, now: "error") == .unknown)
        let all: [Developer.Build] = [.unknown, .fresh, .outdated, .building, .failed(Phrase("а", "a"))]
        #expect(all.filter(\.isProminent) == [.outdated])
    }

    /// A small copy of the project: only what the app is made from counts.
    @Test func hashFollowsTheCode() async throws {
        let fm = FileManager.default
        let copy = fm.temporaryDirectory.appendingPathComponent("hash-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: copy) }
        for folder in ["Sources/App", "Support/ru.lproj", "Tests"] {
            try fm.createDirectory(at: copy.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        try fm.copyItem(at: root.appendingPathComponent("Support/source-hash.sh"), to: copy.appendingPathComponent("Support/source-hash.sh"))
        func write(_ path: String, _ text: String) throws { try Data(text.utf8).write(to: copy.appendingPathComponent(path)) }
        for path in ["Sources/App/a.swift", "Support/How to install.txt", "Package.swift", "build.sh", "ScreenShelf-icon.png", "Tests/a.swift", "README.md"] {
            try write(path, "1")
        }
        func hash() async -> String? { await Developer.output(of: "Support/source-hash.sh", in: copy) }
        let first = await hash()
        #expect(first?.count == 64)
        try write("Tests/a.swift", "2")
        try write("README.md", "2")
        try write("Support/test.sh", "2")
        #expect(await hash() == first)
        for path in ["Sources/App/a.swift", "Support/How to install.txt", "build.sh"] {
            try write(path, "2")
            #expect(await hash() != first, "\(path)")
            try write(path, "1")
            #expect(await hash() == first)
        }
        try write("Sources/App/new file.swift", "")
        #expect(await hash() != first)
    }

    @Test func scriptFailure() async {
        #expect(await Developer.output(of: "no-such-script.sh", in: root) == nil)
    }

    /// The project folder and the hash are written only into local builds.
    @Test func releasesHaveNoDeveloperMenu() throws {
        #expect(Developer.shared.project == nil && !AppState.shared.isDeveloperBuild)
        let build = try String(contentsOf: root.appendingPathComponent("build.sh"), encoding: .utf8)
        let start = try #require(build.range(of: "if [ \"${1:-}\" != \"--release\" ]; then"))
        let end = try #require(build.range(of: "\nfi\n", range: start.upperBound..<build.endIndex))
        for key in ["Add :ScreenShelfProject", "Add :ScreenShelfSources"] {
            let place = try #require(build.range(of: key))
            #expect(start.upperBound < place.lowerBound && place.upperBound < end.lowerBound && build.components(separatedBy: key).count == 2)
        }
        let menu = try String(contentsOf: root.appendingPathComponent("Sources/ScreenShelf/UI/MenuContent.swift"), encoding: .utf8)
        let shown = try #require(menu.range(of: "DeveloperMenu()")), check = try #require(menu.range(of: "if state.isDeveloperBuild {"))
        #expect(check.upperBound < shown.lowerBound)
    }
}
