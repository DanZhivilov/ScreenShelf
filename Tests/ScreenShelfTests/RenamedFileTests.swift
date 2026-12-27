import Foundation
import Testing
@testable import ScreenShelf

extension SharedStateTests {
    /// Files renamed, moved and replaced outside of ScreenShelf.
    @MainActor
    @Suite struct RenamedFileTests {
        let state = AppState.shared
        let fm = FileManager.default
        let folder: URL

        init() throws {
            folder = fm.temporaryDirectory.appendingPathComponent("renamed-\(UUID().uuidString)", isDirectory: true)
            for name in [".Trash", "Other"] {
                try fm.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
            }
            state.history = []
        }

        private func place(_ path: String) -> URL { folder.appendingPathComponent(path) }

        /// Pinned, as after a launch: everything about the file comes from history.json.
        private func add(_ names: String...) throws {
            for name in names {
                try Data(name.utf8).write(to: place(name))
                state.history.append(HistoryItem(originalName: name, currentURL: place(name), category: .other, date: Date(), isVideo: false, pinned: true))
            }
            state.pruneMissing()
            let encoded = try JSONEncoder().encode(state.history)
            state.history = try JSONDecoder().decode([HistoryItem].self, from: encoded)
        }

        private var names: [String] { state.history.map(\.displayName) }
        private func cleanUp() { state.history = []; try? fm.removeItem(at: folder) }

        @Test func renamedAndMoved() throws {
            defer { cleanUp() }
            try add("a.png", "b.png")
            let id = state.history[0].id
            try fm.moveItem(at: place("a.png"), to: place("Отчёт.png"))
            state.pruneMissing()
            #expect(names == ["Отчёт.png", "b.png"])
            try fm.moveItem(at: place("Отчёт.png"), to: place("Other/c.png"))
            state.pruneMissing()
            #expect(names == ["c.png", "b.png"])
            #expect(state.history[0].id == id && state.history[0].isPinned && state.history[0].originalName == "a.png")
            #expect(try String(contentsOf: state.history[0].currentURL, encoding: .utf8) == "a.png")
            try fm.moveItem(at: place("Other"), to: place("New folder"))
            state.pruneMissing()
            #expect(state.history[0].currentURL.path.hasSuffix("/New folder/c.png"))
        }

        @Test func anotherFileGetsTheOldName() throws {
            defer { cleanUp() }
            try add("a.png")
            try fm.moveItem(at: place("a.png"), to: place("b.png"))
            try Data("other".utf8).write(to: place("a.png"))
            state.pruneMissing()
            #expect(names == ["b.png"])
        }

        @Test func namesAreSwapped() throws {
            defer { cleanUp() }
            try add("a.png", "b.png")
            try fm.moveItem(at: place("a.png"), to: place("c.png"))
            try fm.moveItem(at: place("b.png"), to: place("a.png"))
            try fm.moveItem(at: place("c.png"), to: place("b.png"))
            state.pruneMissing()
            #expect(names == ["b.png", "a.png"])
        }

        /// The second screenshot is deleted, and the first one takes its name: one card, not two.
        @Test func takesTheNameOfADeletedOne() throws {
            defer { cleanUp() }
            try add("a.png", "b.png")
            let id = state.history[0].id
            try fm.removeItem(at: place("b.png"))
            try fm.moveItem(at: place("a.png"), to: place("b.png"))
            state.pruneMissing()
            #expect(state.history.map(\.id) == [id] && names == ["b.png"])
        }

        @Test func deletedAndInTheTrash() throws {
            defer { cleanUp() }
            try add("a.png", "b.png", "c.png")
            try fm.moveItem(at: place("a.png"), to: place(".Trash/a.png"))
            try fm.removeItem(at: place("b.png"))
            // A similar file is not the deleted one.
            try Data("b.png".utf8).write(to: place("b copy.png"))
            state.pruneMissing()
            #expect(names == ["c.png"])
        }

        /// Another app saves a new file over the old one, and then it is renamed.
        @Test func savedByAnotherApp() throws {
            defer { cleanUp() }
            try add("a.png")
            try Data("edited".utf8).write(to: place("a.png"), options: .atomic)
            state.pruneMissing()
            #expect(names == ["a.png"])
            try fm.moveItem(at: place("a.png"), to: place("b.png"))
            state.pruneMissing()
            #expect(names == ["b.png"])
        }

        /// In the middle of saving, the old version has a temporary name.
        @Test func whileItIsBeingSaved() throws {
            defer { cleanUp() }
            try add("a.png")
            try fm.moveItem(at: place("a.png"), to: place(".a-temporary.png"))
            try Data("edited".utf8).write(to: place("a.png"))
            state.pruneMissing()
            #expect(names == ["a.png"])
        }

        @Test func movedToTrashFromTheShelfUnderItsNewName() throws {
            defer { cleanUp() }
            try add("a.png")
            let trash = place(".Trash/a.png"), old = state.moveToTrash
            state.moveToTrash = { try FileManager.default.moveItem(at: $0, to: trash); return trash }
            defer { state.moveToTrash = old; state.shelf.toast = nil }
            let card = state.history[0]
            try fm.moveItem(at: place("a.png"), to: place("b.png"))
            state.trash(card)
            #expect(state.history.isEmpty && fm.fileExists(atPath: trash.path) && !fm.fileExists(atPath: place("b.png").path))
        }

        /// An own edit replaces the file too.
        @Test func renamedAfterAnEdit() throws {
            defer { cleanUp() }
            try add("a.png")
            try Data("edited".utf8).write(to: place("a.png"), options: .atomic)
            state.pictureChanged(state.history[0])
            try fm.moveItem(at: place("a.png"), to: place("b.png"))
            state.pruneMissing()
            #expect(names == ["b.png"])
        }

        /// Dropped on the shelf after a rename: it is the same screenshot.
        @Test func droppedUnderItsNewName() throws {
            defer { cleanUp(); state.shelf.toast = nil }
            try add("a.png")
            try fm.moveItem(at: place("a.png"), to: place("b.png"))
            state.addDropped([place("b.png")])
            #expect(names == ["b.png"] && state.history[0].isPinned)
        }

        /// The open shelf learns about it from the folder itself.
        @Test func folderEvent() async throws {
            defer { cleanUp() }
            try add("a.png")
            let watcher = InboxWatcher(url: folder, isKnown: { _ in true }, onNewFiles: { _ in }, onMissing: {}, onChange: { state.followFiles() })
            #expect(watcher.start())
            defer { watcher.stop() }
            try fm.moveItem(at: place("a.png"), to: place("b.png"))
            for _ in 0..<1000 where names != ["b.png"] { try await Task.sleep(for: .milliseconds(10)) }
            #expect(names == ["b.png"])
        }

        /// It runs every time the shelf opens.
        @Test func thousandFilesAreQuick() throws {
            defer { cleanUp() }
            for index in 0..<HistoryStore.limit {
                try Data().write(to: place("\(index).png"))
                state.history.append(HistoryItem(originalName: "a", currentURL: place("\(index).png"), category: .other, date: Date(), isVideo: false))
            }
            state.pruneMissing()
            let time = ContinuousClock().measure { state.pruneMissing() }
            #expect(state.history.count == HistoryStore.limit && time < .milliseconds(200), "\(time)")
        }
    }
}
