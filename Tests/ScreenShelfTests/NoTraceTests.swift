import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ScreenShelf

extension SharedStateTests {
    /// After Hide Private Info the open picture is only in the backup. After Delete Original it is nowhere.
    @MainActor
    @Suite struct NoTraceTests {
        let state = AppState.shared
        let fm = FileManager.default
        let folder: URL
        let confirm: (Int) -> Bool
        let earlier: Set<String>

        init() throws {
            earlier = Set(try fm.contentsOfDirectory(atPath: fm.temporaryDirectory.path))
            folder = fm.temporaryDirectory.appendingPathComponent("trace-\(UUID().uuidString)", isDirectory: true)
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            try fm.createDirectory(at: EditBackup.directory, withIntermediateDirectories: true)
            confirm = state.confirmDeleteOriginal
        }

        private func cleanUp() {
            state.history.forEach { EditBackup.remove($0.id) }
            state.history = []
            state.openEditors = [:]
            state.shelf.toast = nil
            state.shelf.thumbnails = [:]
            state.confirmDeleteOriginal = confirm
            try? fm.removeItem(at: folder)
        }

        private func screenshot(_ ext: String) throws -> URL {
            let url = folder.appendingPathComponent("Скрин.\(ext)")
            if ext == "webp" {
                try #require(Data(base64Encoded: FormatTests.webp)).write(to: url)
            } else {
                let type = try #require(UTType(filenameExtension: ext)).identifier
                let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, type as CFString, 1, nil))
                CGImageDestinationAddImage(destination, TestPicture.draw(900, 300, [.init(text: "+7 777 123 45 67", x: 60, y: 100)]), nil)
                try #require(CGImageDestinationFinalize(destination))
            }
            return url
        }

        private func hide(_ url: URL) async throws -> HistoryItem {
            state.redactFromService([url])
            for _ in 0..<6000 where state.shelf.toast.map({ $0.text.ru.hasSuffix("…") }) ?? true { try await Task.sleep(for: .milliseconds(10)) }
            return try #require(state.history.first)
        }

        private func shows(_ image: CGImage) async throws -> Bool {
            try await !Redactor.privatePlaces(in: image, pixelSize: CGSize(width: image.width, height: image.height)).isEmpty
        }

        /// Every file next to the screenshot, with the app's data and in the temporary folder, hidden ones too,
        /// whose picture still shows the number or whose bytes are the original.
        private func openCopies(of original: Data) async throws -> [String] {
            var found: [String] = []
            // Only what has appeared there during this test: other suites run at the same time and have pictures of their own.
            let temporary = try fm.contentsOfDirectory(at: fm.temporaryDirectory, includingPropertiesForKeys: nil).filter {
                let name = $0.lastPathComponent.lowercased()
                return !earlier.contains($0.lastPathComponent) && (name.contains("screenshelf") || name.hasPrefix("."))
            }
            for root in [folder, AppFolder.url] + temporary {
                let inside = fm.enumerator(at: root, includingPropertiesForKeys: nil)?.compactMap { $0 as? URL } ?? []
                for file in [root] + inside {
                    guard let data = try? Data(contentsOf: file) else { continue }
                    if data == original { found.append(file.lastPathComponent); continue }
                    if let image = EditorRenderer.load(file)?.image, image.width > 100, try await shows(image) { found.append(file.lastPathComponent) }
                }
            }
            return Set(found).sorted()
        }

        @Test(arguments: ["png", "webp", "tif", "jpg", "heic"])
        func onlyInTheBackupAndThenNowhere(ext: String) async throws {
            defer { cleanUp() }
            let url = try screenshot(ext), original = try Data(contentsOf: url)
            let item = try await hide(url)
            #expect(try fm.contentsOfDirectory(atPath: folder.path) == [ext == "webp" ? "Скрин.png" : "Скрин.\(ext)"])
            #expect(try await openCopies(of: original) == [item.id.uuidString], "only the backup")
            state.confirmDeleteOriginal = { _ in true }
            state.deleteOriginals(of: [item])
            #expect(try await openCopies(of: original).isEmpty)
            #expect(try fm.contentsOfDirectory(atPath: EditBackup.directory.path).filter { $0.contains(item.id.uuidString) }.isEmpty)
        }

        /// Icons made from the picture are in the attributes of a file, and macOS moves them to the new one.
        @Test func iconOfTheFile() async throws {
            defer { cleanUp() }
            let url = try screenshot("png"), original = try Data(contentsOf: url)
            #expect(original.withUnsafeBytes { setxattr(url.path, "com.apple.ResourceFork", $0.baseAddress, $0.count, 0, 0) } == 0)
            let item = try await hide(url)
            #expect(getxattr(item.currentURL.path, "com.apple.ResourceFork", nil, 0, 0, 0) < 0)
        }

        /// Previews in memory: the shelf and a window on top.
        @Test func previews() async throws {
            defer { cleanUp() }
            let url = try screenshot("webp")
            state.addDropped([url])
            await state.refreshThumbnail(try #require(state.history.first))
            let before = try #require(state.shelf.thumbnails[state.history[0].id])
            let panel = try #require(FloatingShotController.shared.makePanel([url]))
            defer { panel.close() }
            let item = try await hide(url)
            for _ in 0..<500 where state.shelf.thumbnails[item.id] === before { try await Task.sleep(for: .milliseconds(10)) }
            #expect(state.shelf.thumbnails[item.id] !== before)
            let shown = try #require(panel.shots.first?.image?.cgImage(forProposedRect: nil, context: nil, hints: nil))
            #expect(try await !shows(shown))
        }

        /// ScreenShelf or the Mac stopped in the middle of copying or reverting.
        @Test func leftoversOfACrash() async throws {
            defer { cleanUp() }
            let url = try screenshot("png"), original = try Data(contentsOf: url)
            let item = try await hide(url)
            try original.write(to: EditBackup.directory.appendingPathComponent(".copy-\(UUID().uuidString)"))
            try original.write(to: folder.appendingPathComponent(".screenshelf-restore-\(item.id.uuidString)-1.png"))
            // The next launch.
            EditBackup.removeUnfinishedCopies()
            #expect(try await openCopies(of: original) == [item.id.uuidString])
            #expect(state.hasEditBackup(item))
            try original.write(to: folder.appendingPathComponent(".screenshelf-restore-\(item.id.uuidString)-1.png"))
            state.confirmDeleteOriginal = { _ in true }
            state.deleteOriginals(of: [item])
            #expect(try await openCopies(of: original).isEmpty)
        }

        /// The version from another app is an open picture too.
        @Test func secondOriginal() async throws {
            defer { cleanUp() }
            let item = try await hide(try screenshot("png"))
            let changed = try screenshot("png"), original = try Data(contentsOf: changed)
            #expect(try await hide(changed).id == item.id)
            let base = EditBackup.directory.appendingPathComponent(item.id.uuidString + ".base")
            #expect(try Data(contentsOf: base) == original)
            state.confirmDeleteOriginal = { _ in true }
            // It can't be erased: this must not look like a success.
            chflags(base.path, UInt32(UF_IMMUTABLE))
            state.deleteOriginals(of: [item])
            #expect(state.shelf.toast?.symbol == "exclamationmark.triangle" && state.hasEditBackup(item), "the command stays in the menu")
            chflags(base.path, 0)
            state.deleteOriginals(of: [item])
            #expect(try await openCopies(of: original).isEmpty && !state.hasEditBackup(item))
        }
    }
}
