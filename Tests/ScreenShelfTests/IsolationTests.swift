import AppKit
import Testing
@testable import ScreenShelf

/// Tests and test builds must never touch the history, screenshots or macOS settings of the person who runs them.
/// Support/test.sh also compares the real files before and after a run.
@MainActor
@Suite struct IsolationTests {
    @Test func testsAreNotTheRealApp() {
        #expect(!AppProfile.isReal)
        #expect(Bundle.main.bundleIdentifier != "com.daniil.screenshelf")
    }

    @Test func dataGoesToATemporaryFolder() {
        let folder = AppFolder.url.standardizedFileURL.path
        #expect(folder.hasPrefix(FileManager.default.temporaryDirectory.standardizedFileURL.path))
        #expect(!folder.contains("Application Support"))
    }

    /// A second way to the real folder could miss the check, and that is how a stray file once appeared there.
    @Test func onlyOnePlaceKnowsTheRealFolder() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources")
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        #expect(files.count > 30)
        let direct = try files.filter { file in
            let text = try String(contentsOf: file, encoding: .utf8)
            return text.contains("applicationSupportDirectory") || text.contains("Library/Application Support")
        }
        #expect(direct.map(\.lastPathComponent) == ["AppFolder.swift"])
    }

    @Test func macOSSettingsAreNotChanged() {
        let before = ScreencaptureSettings.current()
        ScreencaptureSettings.save(to: URL(fileURLWithPath: "/tmp/never"))
        ScreencaptureSettings.saveAsFiles()
        #expect(ScreencaptureSettings.current() == before)
    }

    @Test func clipboardAndScreenAreLeftAlone() {
        #expect(AppProfile.pasteboard.name != NSPasteboard.general.name)
        AppState.shared.shelf.show()
        #expect(!AppState.shared.shelf.isVisible)
    }

    @Test func shortcutsAndLoginItemStayWithTheRealApp() {
        let state = AppState.shared
        let login = state.launchAtLogin
        state.registerHotKey()
        state.setLaunchAtLogin(!login)
        #expect(state.hotKeyError == nil)
        #expect(state.loginError == nil)
        #expect(state.launchAtLogin == login)
    }
}
