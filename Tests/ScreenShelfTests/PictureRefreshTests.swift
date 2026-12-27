import AppKit
import Testing
@testable import ScreenShelf

extension SharedStateTests {
    /// After a change every place shows the new picture: the shelf, History and Keep on Top windows.
    @MainActor
    @Suite struct PictureRefreshTests {
        let state = AppState.shared

        private func screenshot() throws -> HistoryItem {
            let url = TestPicture.newURL()
            try TestPicture.save(TestPicture.draw(600, 400, [.init(text: "+7 777 123 45 67", x: 20, y: 20, size: 60)]), to: url)
            return TestPicture.item(url)
        }

        private func cleanUp(_ item: HistoryItem) {
            state.history = []
            state.shelf.thumbnails[item.id] = nil
            state.shelf.toast = nil
            EditBackup.remove(item.id)
            try? FileManager.default.removeItem(at: item.currentURL)
        }

        private func bytes(_ image: NSImage?) -> Data? { image?.tiffRepresentation }

        private func wait(_ what: Comment, until done: () -> Bool) async throws {
            for _ in 0..<1000 where !done() { try await Task.sleep(for: .milliseconds(10)) }
            try #require(done(), what)
        }

        /// What a History tile and the shelf load now.
        private func fresh(_ item: HistoryItem) async -> Data? { bytes(await Thumbnailer.thumbnail(for: item)) }

        @Test func hideThenRevert() async throws {
            let item = try screenshot()
            state.history = [item]
            defer { cleanUp(item) }
            let panel = try #require(FloatingShotController.shared.makePanel([item.currentURL]))
            defer { panel.close() }
            let view = try #require(panel.shots.first)
            await state.refreshThumbnail(item)
            let open = (tile: PictureKey(item), shelf: bytes(state.shelf.thumbnails[item.id]), window: bytes(view.image))

            state.redactPrivate(item)
            try await wait("hidden") { state.hasEditBackup(item) && PictureKey(item) != open.tile && bytes(state.shelf.thumbnails[item.id]) != open.shelf }
            #expect(bytes(state.shelf.thumbnails[item.id]) == (await fresh(item)))
            #expect(bytes(view.image) != open.window)
            let hidden = PictureKey(item)

            state.restoreEdit(item)
            try await wait("reverted") { bytes(state.shelf.thumbnails[item.id]) == open.shelf }
            #expect(PictureKey(item) != hidden)
            #expect(bytes(view.image) == open.window)
        }

        /// The screenshot was renamed while its window was open, and then cropped in the editor.
        @Test func editAfterRename() async throws {
            var item = try screenshot()
            state.history = [item]
            defer { cleanUp(item) }
            let panel = try #require(FloatingShotController.shared.makePanel([item.currentURL]))
            defer { panel.close() }
            let view = try #require(panel.shots.first), before = panel.frame, key = PictureKey(item)
            state.rename(item, to: "renamed-\(UUID().uuidString)")
            item = try #require(state.history.first)
            let model = try #require(EditorModel(item: item))
            model.crop = CGRect(x: 0, y: 0, width: 600, height: 100)
            model.dirty = true
            guard case .saved = await state.saveEdits(model) else { Issue.record("not saved"); return }
            #expect(PictureKey(item) != key)
            #expect(view.image?.size == CGSize(width: 600, height: 100))
            #expect(view.fileURL == item.currentURL)
            #expect(panel.frame.maxY == before.maxY && panel.frame.minX == before.minX)
            #expect(abs(panel.frame.width / panel.frame.height - 6) < 0.2)
        }

        /// A cheat sheet of several screenshots: only the changed one is replaced, even next to a missing file.
        @Test func oneOfSeveral() async throws {
            let first = try screenshot(), second = try screenshot()
            state.history = [first, second]
            defer { cleanUp(first); cleanUp(second) }
            let panel = try #require(FloatingShotController.shared.makePanel([TestPicture.newURL(), first.currentURL, second.currentURL]))
            defer { panel.close() }
            #expect(panel.shots.map(\.fileURL) == [first.currentURL, second.currentURL])
            let before = panel.shots.map { bytes($0.image) }
            #expect(try await Redactor.apply(itemID: second.id, url: second.currentURL).outcome == .hidden(1))
            state.pictureChanged(second)
            #expect(bytes(panel.shots[0].image) == before[0])
            #expect(bytes(panel.shots[1].image) != before[1])
        }
    }
}
