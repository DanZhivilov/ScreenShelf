import AppKit
import Testing
@testable import ScreenShelf

extension SharedStateTests {
    /// Hide Private Info keeps the original. The user is told and can delete it, and nothing deletes it by itself.
    @MainActor
    @Suite struct DeleteOriginalTests {
        let state = AppState.shared

        private func screenshot() throws -> HistoryItem {
            let url = TestPicture.newURL()
            try TestPicture.save(TestPicture.draw(900, 300, [.init(text: "+7 777 123 45 67", x: 60, y: 100)]), to: url)
            return TestPicture.item(url)
        }

        private func hide(_ items: [HistoryItem]) async throws {
            state.history = items
            state.redactPrivate(items)
            for _ in 0..<6000 where state.shelf.toast.map({ $0.text.ru.hasSuffix("…") }) ?? true { try await Task.sleep(for: .milliseconds(10)) }
        }

        private func cleanUp(_ confirm: @escaping (Int) -> Bool) {
            state.history.forEach { EditBackup.remove($0.id); try? FileManager.default.removeItem(at: $0.currentURL) }
            state.history = []
            state.openEditors = [:]
            state.shelf.toast = nil
            state.confirmDeleteOriginal = confirm
        }

        @Test func toldAndDeletedAfterAQuestion() async throws {
            let confirm = state.confirmDeleteOriginal
            defer { cleanUp(confirm) }
            let item = try screenshot()
            try await hide([item])
            let note = try #require(state.shelf.toast?.note)
            #expect(note.text.ru.contains("на этом Маке") && note.text.en.contains("on this Mac"))
            #expect(state.shelf.toast?.actionTitle?.en == "Adjust")

            var asked: [Int] = []
            state.confirmDeleteOriginal = { asked.append($0); return false }
            state.shelf.runToastNote()
            #expect(asked == [1] && state.hasEditBackup(item))

            let hidden = try Data(contentsOf: item.currentURL)
            state.confirmDeleteOriginal = { asked.append($0); return true }
            state.deleteOriginals(of: [item])
            #expect(asked == [1, 1] && !state.hasEditBackup(item))
            #expect(try Data(contentsOf: item.currentURL) == hidden, "the screenshot itself stays hidden")
            let left = try FileManager.default.contentsOfDirectory(atPath: EditBackup.directory.path)
            #expect(!left.contains { $0.contains(item.id.uuidString) })
        }

        @Test func several() async throws {
            let confirm = state.confirmDeleteOriginal
            defer { cleanUp(confirm) }
            let items = [try screenshot(), try screenshot()]
            try await hide(items)
            #expect(state.shelf.toast?.note?.buttonTitle.en == "Delete Originals…")
            var asked = 0
            state.confirmDeleteOriginal = { asked = $0; return true }
            state.shelf.runToastNote()
            #expect(asked == 2 && !items.contains(where: state.hasEditBackup))
        }

        @Test func nothingHiddenNothingToDelete() async throws {
            let confirm = state.confirmDeleteOriginal
            defer { cleanUp(confirm) }
            let url = TestPicture.newURL()
            try TestPicture.save(TestPicture.draw(900, 300, [.init(text: "Hello world", x: 60, y: 100)]), to: url)
            try await hide([TestPicture.item(url)])
            #expect(state.shelf.toast != nil && state.shelf.toast?.note == nil)
        }

        /// The open editor works with the original.
        @Test func notUnderAnOpenEditor() async throws {
            let confirm = state.confirmDeleteOriginal
            defer { cleanUp(confirm) }
            let item = try screenshot()
            try await hide([item])
            state.confirmDeleteOriginal = { _ in true }
            state.openEditors[item.id] = try #require(EditorModel(item: item))
            state.deleteOriginals(of: [item])
            #expect(state.hasEditBackup(item))
            #expect(state.shelf.toast?.text.en.contains("editor") == true)
        }
    }
}
