import AppKit
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import ScreenShelf

extension SharedStateTests {
    /// The editor and Hide Private Info keep one frame, so they don't touch GIFs. Copying keeps the animation.
    @MainActor
    @Suite struct GIFTests {
        let state = AppState.shared
        let phone = "+7 777 123 45 67"

        private func gif(frames: Int = 3) throws -> HistoryItem {
            let url = TestPicture.newURL("gif")
            let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.gif.identifier as CFString, frames, nil))
            for frame in 0..<frames {
                CGImageDestinationAddImage(destination, TestPicture.draw(900, 300, [.init(text: phone, x: 60 + CGFloat(frame) * 20, y: 100)]),
                                           [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]] as CFDictionary)
            }
            try #require(CGImageDestinationFinalize(destination))
            return TestPicture.item(url)
        }

        private func picture() throws -> HistoryItem {
            let url = TestPicture.newURL()
            try TestPicture.save(TestPicture.draw(900, 300, [.init(text: phone, x: 60, y: 100)]), to: url)
            return TestPicture.item(url)
        }

        private func cleanUp() {
            state.history.forEach { EditBackup.remove($0.id); try? FileManager.default.removeItem(at: $0.currentURL) }
            state.history = []
            state.openEditors = [:]
            state.shelf.toast = nil
        }

        private func frames(_ item: HistoryItem) -> Int {
            CGImageSourceCreateWithURL(item.currentURL as CFURL, nil).map(CGImageSourceGetCount) ?? 0
        }

        private func waitForResult() async throws {
            for _ in 0..<6000 where state.shelf.toast.map({ $0.text.ru.hasSuffix("…") }) ?? true { try await Task.sleep(for: .milliseconds(10)) }
        }

        @Test func copiedAsAFile() throws {
            defer { cleanUp() }
            let item = try gif()
            state.history = [item]
            let pasteboard = AppProfile.pasteboard
            state.copy(item)
            let files = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
            #expect(files?.map(\.standardizedFileURL) == [item.currentURL.standardizedFileURL])
            #expect(pasteboard.data(forType: .tiff) == nil, "a still picture would be pasted instead of the file")
            #expect(frames(item) == 3)
            // An ordinary screenshot is still copied as a picture.
            let still = try picture()
            state.history.append(still)
            state.copy(still)
            #expect(pasteboard.data(forType: .tiff) != nil)
        }

        @Test func copiedFromItsWindow() throws {
            defer { cleanUp() }
            let item = try gif()
            state.history = [item]
            let panel = try #require(FloatingShotController.shared.makePanel([item.currentURL]))
            defer { panel.close() }
            let shot = try #require(panel.shots.first), menu = try #require(shot.menu(for: NSEvent()))
            let copy = try #require(menu.items.first { [tr("Копировать", "Copy")].contains($0.title) })
            _ = shot.perform(try #require(copy.action))
            let files = AppProfile.pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]
            #expect(files?.first?.lastPathComponent == item.currentURL.lastPathComponent)
        }

        @Test func editorSaysWhyNot() throws {
            defer { cleanUp() }
            let item = try gif()
            state.history = [item]
            state.openEditor(item)
            #expect(state.openEditors.isEmpty)
            #expect(state.shelf.toast?.text == HistoryItem.gifNote)
        }

        @Test func hidingSaysWhyNot() async throws {
            defer { cleanUp() }
            let item = try gif(), before = try Data(contentsOf: item.currentURL)
            state.history = [item]
            state.redactPrivate([item])
            #expect(state.shelf.toast?.text.en.contains("GIF") == true && state.shelf.toast?.text.en.contains("not hidden") == true)
            #expect(try Data(contentsOf: item.currentURL) == before && !state.hasEditBackup(item))
        }

        /// The others are hidden, and the result says that the GIF is not.
        @Test func hidingSeveral() async throws {
            defer { cleanUp() }
            let animated = try gif(), still = try picture()
            state.history = [animated, still]
            state.redactPrivate([animated, still])
            try await waitForResult()
            #expect(frames(animated) == 3 && state.hasEditBackup(still) && !state.hasEditBackup(animated))
            #expect(state.shelf.toast?.text.en.contains("GIFs not hidden: 1") == true, "\(state.shelf.toast?.text.en ?? "")")
            #expect(state.shelf.toast?.symbol == "exclamationmark.triangle")
        }

        /// The last line of defense, whoever calls it.
        @Test func redactorItself() async throws {
            defer { cleanUp() }
            let item = try gif()
            state.history = [item]
            await #expect(throws: Redactor.Failure.self) { try await Redactor.apply(itemID: item.id, url: item.currentURL) }
            #expect(frames(item) == 3)
        }
    }
}
