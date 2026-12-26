import Foundation
import Testing
@testable import ScreenShelf

@MainActor
@Suite struct CaptureFolderTests {
    private let fm = FileManager.default
    private let home = URL(fileURLWithPath: "/Users/test", isDirectory: true)

    private func resolve(_ values: [String: String]) -> ScreencaptureSettings {
        ScreencaptureSettings.resolve(home: home) { values[$0] }
    }

    private func makeFolder() throws -> URL {
        let dir = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func write(_ url: URL, marked: Bool, date: Date = Date()) throws {
        try Data("x".utf8).write(to: url)
        if marked {
            #expect(setxattr(url.path, InboxWatcher.captureMarker, "1", 1, 0, 0) == 0)
        }
        try fm.setAttributes([.creationDate: date, .modificationDate: date], ofItemAtPath: url.path)
    }

    // MARK: macOS settings

    @Test func folderSettings() {
        #expect(resolve([:]).screenshots.path == "/Users/test/Desktop")
        #expect(resolve(["location": "~/Shots"]).folders.map(\.path) == ["/Users/test/Shots"])
        #expect(resolve(["location": "/Volumes/Disk/Shots/"]).screenshots.path == "/Volumes/Disk/Shots")
        let split = resolve(["location": "~/A", "location-screenshot": "~/B", "location-screenrecording": "~/C"])
        #expect(split.folders.map(\.path) == ["/Users/test/B", "/Users/test/C"])
    }

    @Test func clipboardTarget() {
        #expect(resolve([:]).savesFiles)
        #expect(!resolve(["target": "clipboard"]).savesFiles)
        #expect(resolve(["target": "clipboard", "target-screenshot": "file"]).savesFiles)
    }

    @Test func folderProblems() throws {
        let dir = try makeFolder()
        defer { try? fm.removeItem(at: dir) }
        #expect(FolderProblem.check(dir) == nil)
        let gone = dir.appendingPathComponent("gone")
        #expect(FolderProblem.check(gone) == .missing(gone))
        try fm.setAttributes([.posixPermissions: 0], ofItemAtPath: dir.path)
        #expect(FolderProblem.check(dir) == .denied(dir))
        try fm.setAttributes([.posixPermissions: 0o700], ofItemAtPath: dir.path)
    }

    @Test func disconnectedDriveKeepsHistory() {
        func offline(_ path: String) -> Bool { AppState.isOnDisconnectedDrive(URL(fileURLWithPath: path)) }
        #expect(offline("/Volumes/No Such Drive 4821/Shots/a.png"))
        #expect(!offline("/Users/test/Desktop/a.png"))
    }

    // MARK: What is a screenshot

    @Test(arguments: ["Bildschirmfoto 2026-12-24 um 10.12.00.png", "Capture d’écran 2026-12-24.png",
                      "スクリーンショット 2026-12-24.png", "截屏2026-12-24.png", "Bildschirmaufnahme 2026-12-24.mov"])
    func localizedNames(name: String) {
        #expect(InboxWatcher.isSystemCapture(URL(fileURLWithPath: "/tmp/\(name)")))
    }

    /// Old files keep their names when they are moved to the folder, whatever they are called.
    @Test(arguments: ["Screenshot 2025-12-24 at 10.12.00.png", "Снимок экрана 2025-12-24 в 10.12.00.png", "Screen Recording 2025-12-24.mov"])
    func oldFilesAreNotNew(name: String) throws {
        let dir = try makeFolder()
        defer { try? fm.removeItem(at: dir) }
        let file = dir.appendingPathComponent(name)
        try write(file, marked: false, date: Date().addingTimeInterval(-365 * 86400))
        #expect(!InboxWatcher.isCapture(file))
        // A URL remembers the dates it has read, so make a new one.
        try write(file, marked: false)
        #expect(InboxWatcher.isCapture(URL(fileURLWithPath: file.path)))
    }

    /// Markup in Preview changes the modification date of an old screenshot, but it is still old.
    @Test func editedOldScreenshotIsNotNew() throws {
        let dir = try makeFolder()
        defer { try? fm.removeItem(at: dir) }
        let shot = dir.appendingPathComponent("Screenshot 2025-12-24.png"), recording = dir.appendingPathComponent("Screen Recording.mov")
        for file in [shot, recording] {
            try write(file, marked: true)
            try fm.setAttributes([.creationDate: Date().addingTimeInterval(-3600), .modificationDate: Date()], ofItemAtPath: file.path)
        }
        #expect(!InboxWatcher.isCapture(shot))
        // A recording is created when it starts, an hour before it is saved.
        #expect(InboxWatcher.isCapture(recording))
    }

    @Test func movedOldFilesAreIgnoredByTheWatcher() async throws {
        let dir = try makeFolder(), other = try makeFolder()
        defer { [dir, other].forEach { try? fm.removeItem(at: $0) } }
        let old = other.appendingPathComponent("Screenshot 2025-12-24.png"), new = other.appendingPathComponent("Screenshot 2026-12-24.png")
        try write(old, marked: true, date: Date().addingTimeInterval(-365 * 86400))
        try write(new, marked: true)
        var found: [String] = []
        let watcher = InboxWatcher(url: dir, isKnown: { _ in false }, onNewFiles: { found += $0.map(\.lastPathComponent) }, onMissing: {})
        #expect(watcher.start())
        defer { watcher.stop() }
        for file in [old, new] { try fm.moveItem(at: file, to: dir.appendingPathComponent(file.lastPathComponent)) }
        for _ in 0..<40 where found.isEmpty { try await Task.sleep(for: .milliseconds(50)) }
        try await Task.sleep(for: .milliseconds(300))
        #expect(found == [new.lastPathComponent])
    }

    @Test func markerWorksWithAnyName() throws {
        let dir = try makeFolder()
        defer { try? fm.removeItem(at: dir) }
        let marked = dir.appendingPathComponent("My shot.png")
        let plain = dir.appendingPathComponent("photo.png")
        let old = dir.appendingPathComponent("old.png")
        try write(marked, marked: true)
        try write(plain, marked: false)
        try write(old, marked: true, date: Date().addingTimeInterval(-3600))
        #expect(InboxWatcher.isCapture(marked))
        #expect(!InboxWatcher.isCapture(plain))
        #expect(!InboxWatcher.isCapture(old))
    }

    /// The whole path: a new file is noticed once, and renaming or editing it doesn't start a loop.
    @Test func watcherReportsEachScreenshotOnce() async throws {
        let dir = try makeFolder()
        defer { try? fm.removeItem(at: dir) }
        try write(dir.appendingPathComponent("existing.png"), marked: true)

        var found: [String] = []
        var known: Set<String> = []
        let watcher = InboxWatcher(
            url: dir,
            isKnown: { known.contains($0.lastPathComponent) },
            onNewFiles: { found += $0.map(\.lastPathComponent) },
            onMissing: {}
        )
        #expect(watcher.start())
        defer { watcher.stop() }

        let shot = dir.appendingPathComponent("Custom 1.png")
        try write(shot, marked: true)
        try await Task.sleep(for: .milliseconds(300))
        let renamed = try FileOrganizer.rename(shot, toBase: "safari-lemon-pasta")
        try await Task.sleep(for: .milliseconds(300))

        // Editing puts a new file in place of the old one.
        known.insert(renamed.lastPathComponent)
        try fm.removeItem(at: renamed)
        try write(renamed, marked: true)

        // The marker appears later than the file.
        let late = dir.appendingPathComponent("Late.png")
        try write(late, marked: false)
        try await Task.sleep(for: .milliseconds(150))
        #expect(setxattr(late.path, InboxWatcher.captureMarker, "1", 1, 0, 0) == 0)
        try await Task.sleep(for: .milliseconds(2500))

        #expect(found == ["Custom 1.png", "Late.png"])
    }

    // MARK: Languages

    @Test func recognitionLanguages() {
        let supported = ["en-US", "de-DE", "zh-Hans", "zh-Hant", "ja-JP", "ru-RU"]
        func list(_ preferred: String...) -> [String] {
            RecognitionLanguages.list(preferred: preferred, supported: supported)
        }
        #expect(list("en-KZ", "ru-KZ", "kk-KZ") == ["ru-RU", "en-US"])
        #expect(list("de-AT") == ["de-DE", "ru-RU", "en-US"])
        #expect(list("zh-Hant-TW", "ja-JP") == ["zh-Hant", "ja-JP", "ru-RU", "en-US"])
    }

    @Test(arguments: ["柠檬意大利面食谱", "レモンパスタの作り方", "레몬 파스타 요리법", "Größe der Straßenkarte"])
    func namesInOtherLanguages(heading: String) {
        let line = WindowText.Line(text: heading, frame: CGRect(x: 80, y: 80, width: 400, height: 40))
        let window = WindowText(lines: [line], width: 900, height: 600, showsTop: false)
        #expect(SubjectFinder.subject(app: "safari", in: window) == .title(heading))
        #expect(Namer.fileTitle(heading) == heading.replacing(" ", with: "-"))
    }
}
