import Foundation
import Testing
@testable import ScreenShelf

extension SharedStateTests {
    /// Originals are not blurred: they go away with a deleted screenshot, and only with a deleted one.
    @MainActor
    @Suite struct OriginalCleanupTests {
        let state = AppState.shared
        let fm = FileManager.default
        let folder: URL
        let day: TimeInterval = 24 * 60 * 60

        init() throws {
            folder = fm.temporaryDirectory.appendingPathComponent("cleanup-\(UUID().uuidString)", isDirectory: true)
            for name in [".Trash", "Other"] {
                try fm.createDirectory(at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
            }
            // Nothing from other tests.
            try? fm.removeItem(at: EditBackup.directory)
            try fm.createDirectory(at: EditBackup.directory, withIntermediateDirectories: true)
            state.history = []
            let trash = folder.appendingPathComponent(".Trash")
            state.moveToTrash = { file in
                let place = trash.appendingPathComponent(UUID().uuidString + ".png")
                try FileManager.default.moveItem(at: file, to: place)
                return place
            }
        }

        private func place(_ path: String) -> URL { folder.appendingPathComponent(path) }

        /// A screenshot in the history with a kept original.
        private func edited(_ name: String = "a.png", remembered: Bool = true) throws -> HistoryItem {
            let url = place(name)
            try Data("blurred \(UUID())".utf8).write(to: url)
            let item = HistoryItem(originalName: name, currentURL: url, category: .other, date: Date(), isVideo: false)
            try Data("private".utf8).write(to: EditBackup.directory.appendingPathComponent(item.id.uuidString))
            if remembered { EditBackup.remember(item.id, at: url) }
            state.history.insert(item, at: 0)
            return item
        }

        private func sweep(_ erase: EditBackup.Erase, after: TimeInterval = 0) -> Set<UUID> {
            EditBackup.sweep(history: state.history, erase: erase, now: Date().addingTimeInterval(after))
        }

        // MARK: Deleted in ScreenShelf

        @Test func quitErasesTheOriginalOfADeletedScreenshot() throws {
            let item = try edited()
            state.trash(item)
            #expect(EditBackup.exists(item.id))
            state.saveBeforeQuit()
            #expect(!EditBackup.exists(item.id))
            #expect(try fm.contentsOfDirectory(atPath: EditBackup.directory.path).isEmpty)
        }

        @Test func undoKeepsTheOriginal() throws {
            let item = try edited()
            state.trash(item)
            state.undoTrash()
            state.saveBeforeQuit()
            #expect(EditBackup.exists(item.id))
            #expect(sweep(.all, after: 3 * day).isEmpty)
            #expect(EditBackup.exists(item.id))
        }

        @Test func originalLivesForADay() throws {
            let item = try edited()
            state.trash(item)
            _ = sweep(.overdue, after: day - 60)
            #expect(EditBackup.exists(item.id))
            _ = sweep(.overdue, after: day + 60)
            #expect(!EditBackup.exists(item.id))
        }

        @Test func nextDeletionErasesThePreviousOne() throws {
            let first = try edited("a.png"), second = try edited("b.png")
            state.trash(first)
            state.trash(second)
            #expect(!EditBackup.exists(first.id))
            #expect(EditBackup.exists(second.id))
        }

        /// The app crashed or the Mac lost power: the queue is on disk.
        @Test func launchFinishesTheQueue() throws {
            let item = try edited()
            state.trash(item)
            _ = sweep(.queued)
            #expect(!EditBackup.exists(item.id))
        }

        @Test func emptiedTrashStillCounts() throws {
            let item = try edited()
            state.trash(item)
            try fm.removeItem(at: place(".Trash"))
            #expect(sweep(.all).isEmpty)
            #expect(!EditBackup.exists(item.id))
        }

        /// Put Back in Finder, not Undo in ScreenShelf.
        @Test func putBackInFinderKeepsTheOriginal() throws {
            let item = try edited()
            state.trash(item)
            let file = try #require(try fm.contentsOfDirectory(at: place(".Trash"), includingPropertiesForKeys: nil).first)
            try fm.moveItem(at: file, to: item.currentURL)
            state.saveBeforeQuit()
            #expect(EditBackup.exists(item.id))
            #expect(sweep(.overdue).isEmpty)
        }

        // MARK: Deleted in Finder

        @Test func deletedInFinder() throws {
            let item = try edited()
            try fm.moveItem(at: item.currentURL, to: place(".Trash/a.png"))
            // At launch it is only noticed, then it has a day.
            #expect(sweep(.queued).isEmpty)
            _ = sweep(.overdue, after: day - 60)
            #expect(EditBackup.exists(item.id))
            _ = sweep(.overdue, after: day + 60)
            #expect(!EditBackup.exists(item.id))
        }

        /// ScreenShelf often gives a freed name to the next screenshot.
        @Test func deletedInFinderAndTheNameIsTaken() throws {
            let item = try edited()
            try fm.moveItem(at: item.currentURL, to: place(".Trash/a.png"))
            let next = try edited("a.png")
            _ = sweep(.all)
            #expect(!EditBackup.exists(item.id))
            #expect(EditBackup.exists(next.id))
        }

        // MARK: The screenshot is alive

        @Test func pushedOutOfTheHistory() throws {
            let item = try edited()
            state.history = []
            #expect(sweep(.all, after: 3 * day).isEmpty)
            #expect(EditBackup.exists(item.id))
        }

        @Test func movedAndRenamed() throws {
            let item = try edited()
            try fm.moveItem(at: item.currentURL, to: place("Other/new name.png"))
            state.history = []
            #expect(sweep(.all, after: 3 * day).isEmpty)
            #expect(EditBackup.exists(item.id))
        }

        /// Many apps save a new file in place of the old one.
        @Test func savedByAnotherApp() throws {
            let item = try edited()
            try Data("marked up".utf8).write(to: item.currentURL, options: .atomic)
            #expect(sweep(.all).isEmpty)
            try fm.moveItem(at: item.currentURL, to: place("Other/moved.png"))
            state.history = []
            #expect(sweep(.all).isEmpty)
            #expect(EditBackup.exists(item.id))
        }

        /// Edits from 2.14.1 have no saved place.
        @Test func oldEditsGetAPlace() throws {
            let item = try edited(remembered: false)
            #expect(sweep(.queued).isEmpty)
            try fm.moveItem(at: item.currentURL, to: place(".Trash/a.png"))
            _ = sweep(.all)
            #expect(!EditBackup.exists(item.id))
        }

        // MARK: Not found

        @Test func unknownIsKeptAndShown() throws {
            let lost = try edited("lost.png"), old = try edited("old.png", remembered: false), alive = try edited("alive.png")
            state.history.removeAll { $0.id != alive.id }
            try fm.removeItem(at: lost.currentURL)
            #expect(sweep(.all, after: 3 * day) == [lost.id, old.id])
            #expect(EditBackup.exists(lost.id) && EditBackup.exists(old.id))
        }

        /// A card of a file that is not there any more: it may have been moved.
        @Test func removingTheCardOfAMissingFileKeepsTheOriginal() throws {
            let item = try edited()
            try fm.moveItem(at: item.currentURL, to: place("Other/moved.png"))
            state.trash(item)
            state.saveBeforeQuit()
            #expect(state.history.isEmpty)
            #expect(EditBackup.exists(item.id))
        }

        @Test func disconnectedDriveIsNotShown() throws {
            var item = try edited()
            try fm.removeItem(at: item.currentURL)
            item.currentURL = URL(fileURLWithPath: "/Volumes/No Such Drive 4821/a.png")
            state.history = [item]
            #expect(sweep(.all, after: 3 * day).isEmpty)
            #expect(EditBackup.exists(item.id))
        }

        @Test func settingsCountAndDelete() throws {
            defer { state.confirmDeleteOriginals = { _ in false } }
            let lost = try edited("lost.png"), alive = try edited("alive.png")
            state.history.removeAll { $0.id == lost.id }
            try fm.removeItem(at: lost.currentURL)
            state.checkOriginals()
            #expect(state.lostOriginals == [lost.id])

            state.confirmDeleteOriginals = { _ in false }
            state.deleteLostOriginals()
            #expect(EditBackup.exists(lost.id))

            state.confirmDeleteOriginals = { _ in true }
            state.deleteLostOriginals()
            #expect(!EditBackup.exists(lost.id))
            #expect(EditBackup.exists(alive.id))
            #expect(state.lostOriginals.isEmpty)
        }

        // MARK: Back on the shelf

        @Test func droppedScreenshotFindsItsOriginal() throws {
            let item = try edited()
            let moved = place("Other/moved.png")
            try fm.moveItem(at: item.currentURL, to: moved)
            state.history = []
            state.addDropped([moved, try { let u = place("stranger.png"); try Data("x".utf8).write(to: u); return u }()])
            let back = try #require(state.history.first { $0.displayName == "moved.png" })
            #expect(back.id == item.id)
            #expect(state.hasEditBackup(back))
            #expect(state.history.count { state.hasEditBackup($0) } == 1)
        }

        /// Moving to another drive makes a new file with the same contents.
        @Test func droppedFromAnotherDriveFindsItsOriginal() throws {
            let item = try edited()
            try Data(try #require(EditBackup.fingerprint(item.currentURL)).utf8)
                .write(to: EditBackup.directory.appendingPathComponent(item.id.uuidString + ".sha256"))
            let copy = place("Other/copy.png")
            try fm.copyItem(at: item.currentURL, to: copy)
            // While the screenshot itself is found, a copy is just a copy.
            state.history = []
            #expect(EditBackup.owner(of: copy, besides: []) == nil)
            try fm.removeItem(at: item.currentURL)
            state.addDropped([copy])
            #expect(state.history.first?.id == item.id)
            #expect(sweep(.all).isEmpty)
        }
    }
}
