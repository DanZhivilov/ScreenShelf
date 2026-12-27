import Foundation
import Testing
@testable import ScreenShelf

extension SharedStateTests {
    /// The shelf hides by itself, but not in the middle of something, and it never stays for good.
    @MainActor
    @Suite struct ShelfHidingTests {
        let state = AppState.shared
        var shelf: ShelfController { state.shelf }

        private func screenshot(_ name: String) throws -> HistoryItem {
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("hiding-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let url = folder.appendingPathComponent(name)
            try Data(name.utf8).write(to: url)
            return TestPicture.item(url)
        }

        private func start(_ items: [HistoryItem]) {
            state.history = items
            state.pending = []
            shelf.toast = nil
            shelf.countsWithoutWindow = true
            shelf.hovering = true
            shelf.hovering = false
            #expect(shelf.isAboutToHide)
        }

        private func cleanUp() {
            shelf.cancelRename()
            shelf.dropTargeted = false
            shelf.release("drag")
            shelf.toast = nil
            shelf.countsWithoutWindow = false
            shelf.hovering = true
            shelf.hovering = false
            state.pending = []
            state.history.forEach { try? FileManager.default.removeItem(at: $0.currentURL.deletingLastPathComponent()) }
            state.history = []
        }

        /// It used to stay for good: nothing started the countdown when the last screenshot was gone.
        @Test func deletedWhileItWasNamed() async throws {
            defer { cleanUp() }
            start([])
            let gone = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
            let placeholder = TestPicture.item(gone)
            state.pending = [placeholder]
            #expect(!shelf.isAboutToHide)
            await state.handle(Job(url: gone, app: nil, placeholderID: placeholder.id))
            #expect(state.pending.isEmpty && shelf.isAboutToHide)
        }

        @Test func typingAName() throws {
            defer { cleanUp() }
            let item = try screenshot("a.png")
            start([item])
            shelf.beginRename(item)
            #expect(!shelf.isAboutToHide && shelf.draft == "a")
            shelf.draft = "Отчёт"
            // The field is left: a click elsewhere or another app.
            shelf.commitRename()
            #expect(state.history[0].displayName == "Отчёт.png" && shelf.renamingID == nil && shelf.isAboutToHide)
            #expect(FileManager.default.fileExists(atPath: state.history[0].currentURL.path))
        }

        @Test func clickOnAnotherName() throws {
            defer { cleanUp() }
            let first = try screenshot("a.png"), second = try screenshot("b.png")
            start([first, second])
            shelf.beginRename(first)
            shelf.draft = "typed"
            shelf.beginRename(second)
            #expect(state.history.map(\.displayName) == ["typed.png", "b.png"])
            #expect(shelf.renamingID == second.id && shelf.draft == "b")
        }

        @Test func escapeAndNoChanges() throws {
            defer { cleanUp() }
            // Such a name would be cleaned if it were saved.
            let item = try screenshot("a  b .png")
            start([item])
            shelf.beginRename(item)
            shelf.draft = "typed"
            shelf.cancelRename()
            shelf.commitRename()
            #expect(state.history[0].displayName == "a  b .png" && shelf.isAboutToHide)
            shelf.beginRename(item)
            shelf.commitRename()
            #expect(state.history[0].displayName == "a  b .png")
        }

        @Test func draggingAFile() throws {
            defer { cleanUp() }
            start([])
            // Out of the shelf: the mouse leaves it.
            shelf.hovering = true
            shelf.hold("drag")
            shelf.hovering = false
            #expect(!shelf.isAboutToHide)
            shelf.release("drag")
            #expect(shelf.isAboutToHide)
            // To the shelf.
            shelf.dropTargeted = true
            #expect(!shelf.isAboutToHide)
            shelf.dropTargeted = false
            #expect(shelf.isAboutToHide)
        }

        @Test func toastIsVisible() {
            defer { cleanUp() }
            start([])
            shelf.showToast(Phrase("Готово", "Done"))
            #expect(!shelf.isAboutToHide)
            shelf.runToastAction()
            #expect(shelf.isAboutToHide)
        }
    }
}
