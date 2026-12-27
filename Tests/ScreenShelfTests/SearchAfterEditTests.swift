import AppKit
import Testing
@testable import ScreenShelf

extension SharedStateTests {
    /// Search must not find what is hidden on the picture.
    @MainActor
    @Suite struct SearchAfterEditTests {
        let state = AppState.shared

        private func screenshot() async throws -> HistoryItem {
            let url = TestPicture.newURL()
            try TestPicture.save(TestPicture.draw(1000, 500, [
                .init(text: "Lenina street", x: 60, y: 80, size: 50), .init(text: "Delivery tomorrow", x: 60, y: 300, size: 50),
            ]), to: url)
            let text = await OCRService.recognize(url: url).map(\.text).joined(separator: "\n")
            let item = TestPicture.item(url, searchText: Processor.searchable(text))
            #expect(state.matches(item, query: "Lenina") && state.matches(item, query: "Delivery"))
            return item
        }

        private func cleanUp(_ item: HistoryItem) {
            state.history = []
            state.shelf.toast = nil
            EditBackup.remove(item.id)
            try? FileManager.default.removeItem(at: item.currentURL)
        }

        private func finds(_ word: String) -> Bool { state.history.contains { state.matches($0, query: word) } }

        private func wait(until done: () -> Bool) async throws {
            for _ in 0..<1000 where !done() { try await Task.sleep(for: .milliseconds(10)) }
            try #require(done())
        }

        private func hideStreet(_ item: HistoryItem) async throws {
            let model = try #require(EditorModel(item: item))
            model.annotations.append(Annotation(shape: .blur(CGRect(x: 0, y: 50, width: 1000, height: 120), .cover, 1), ink: .red, width: 4))
            model.dirty = true
            guard case .saved = await state.saveEdits(model) else { Issue.record("not saved"); return }
        }

        private func onDisk() throws -> String {
            state.saveBeforeQuit()
            return try String(contentsOf: HistoryStore().fileURL, encoding: .utf8)
        }

        @Test func hiddenByHandAndReverted() async throws {
            let item = try await screenshot()
            state.history = [item]
            defer { cleanUp(item) }
            try await hideStreet(item)
            // At once, before the new picture is read.
            #expect(!finds("Lenina"))
            #expect(try !onDisk().contains("Lenina"))
            try await wait { finds("Delivery") }
            #expect(!finds("Lenina"))

            state.restoreEdit(item)
            try await wait { finds("Lenina") }
            #expect(finds("Delivery"))
        }

        @Test func hiddenAutomatically() async throws {
            let url = TestPicture.newURL()
            try TestPicture.save(TestPicture.draw(1000, 400, [.init(text: "Anna 8.777.123.45.67", x: 60, y: 100, size: 50)]), to: url)
            // As an earlier version saved it.
            let item = TestPicture.item(url, searchText: "Anna 8.777.123.45.67")
            state.history = [item]
            defer { cleanUp(item) }
            state.redactPrivate(item)
            try await wait { state.hasEditBackup(item) && finds("Anna") && !finds("777") }
        }

        /// Two changes in a row: the text of the last picture wins.
        @Test func quickChanges() async throws {
            let item = try await screenshot()
            state.history = [item]
            defer { cleanUp(item) }
            try await hideStreet(item)
            state.restoreEdit(item)
            try await hideStreet(item)
            try await wait { finds("Delivery") }
            try await Task.sleep(for: .milliseconds(500))
            #expect(!finds("Lenina"))
        }

        // MARK: Screenshots edited in earlier versions

        @Test func oldTextIsRemovedOnce() throws {
            let edited = TestPicture.item(TestPicture.newURL(), searchText: "Lenina street"), other = TestPicture.item(TestPicture.newURL(), searchText: "Other text")
            let defaults = UserDefaults.standard, key = AppState.oldTextKey, saved = defaults.object(forKey: key)
            defer { cleanUp(edited); defaults.set(saved, forKey: key) }
            try FileManager.default.createDirectory(at: EditBackup.directory, withIntermediateDirectories: true)
            try Data("original".utf8).write(to: EditBackup.directory.appendingPathComponent(edited.id.uuidString))
            state.history = [edited, other]
            defaults.removeObject(forKey: key)
            state.removeOldSearchText()
            var expected = edited
            expected.searchText = nil
            #expect(state.history == [expected, other])
            #expect(try String(contentsOf: HistoryStore().fileURL, encoding: .utf8).contains("Other text"))
            #expect(try !String(contentsOf: HistoryStore().fileURL, encoding: .utf8).contains("Lenina"))
            // The next launch leaves everything as it is.
            state.history = [edited, other]
            state.removeOldSearchText()
            #expect(state.history == [edited, other])
        }

        /// The history could not be read this time: try again at the next launch.
        @Test func unreadableHistoryIsNotDone() throws {
            let defaults = UserDefaults.standard, key = AppState.oldTextKey, saved = defaults.object(forKey: key)
            let file = HistoryStore().fileURL
            defer { defaults.set(saved, forKey: key); try? FileManager.default.removeItem(at: file) }
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data("broken".utf8).write(to: file)
            state.history = []
            defaults.removeObject(forKey: key)
            state.removeOldSearchText()
            #expect(!defaults.bool(forKey: key))
        }
    }
}
