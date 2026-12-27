import Foundation
import Testing
@testable import ScreenShelf

struct HistoryStoreTests {
    func item(_ n: Int, pinned: Bool = false) -> HistoryItem {
        HistoryItem(
            originalName: "s\(n).png",
            currentURL: URL(fileURLWithPath: "/tmp/s\(n).png"),
            category: .other,
            app: nil,
            date: Date(timeIntervalSince1970: TimeInterval(n)),
            isVideo: false,
            duration: nil,
            pinned: pinned ? true : nil
        )
    }

    @Test func pinnedSurviveLimit() {
        var items = (0..<(HistoryStore.limit + 10)).map { item($0) }
        items.append(item(9_999_999, pinned: true))
        let trimmed = HistoryStore.trimmed(items)
        #expect(trimmed.count == HistoryStore.limit + 1)
        #expect(trimmed.contains { $0.originalName == "s9999999.png" })
    }

    @Test func oldJSONWithoutPinnedDecodes() throws {
        let json = """
        [{"id":"7D3C2A9E-1111-4C33-9E7A-2B1C3D4E5F60","originalName":"a.png","currentURL":"file:///tmp/a.png",
          "category":"Прочее","date":"2026-12-01T10:00:00Z","isVideo":false,"failed":false}]
        """
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let items = try decoder.decode([HistoryItem].self, from: Data(json.utf8))
        #expect(items.count == 1)
        #expect(items[0].isPinned == false)
    }

    private func temporaryFolder() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    @Test func savedHistoryLoadsBack() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(folder: folder)
        store.save([item(1)])
        store.save([item(3), item(2, pinned: true)])
        store.flush()
        let loaded = HistoryStore(folder: folder).load()
        #expect(loaded.map(\.originalName) == ["s3.png", "s2.png"])
        #expect(loaded[1].isPinned)
    }

    @Test func damagedHistoryIsKept() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(folder: folder)
        try Data("[{broken".utf8).write(to: store.fileURL)
        #expect(store.load().isEmpty)
        store.save([item(1)])
        store.flush()
        #expect(try copies(folder) == ["[{broken"])
    }

    private func copies(_ folder: URL) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasPrefix("history.damaged") }.sorted()
            .map { try String(contentsOf: folder.appendingPathComponent($0), encoding: .utf8) }
    }

    /// A folder with a saved history whose text is changed.
    private func damaged(_ items: [HistoryItem], _ change: (String) -> String) throws -> (store: HistoryStore, text: String) {
        let store = HistoryStore(folder: try temporaryFolder())
        store.save(items)
        store.flush()
        let text = change(try String(contentsOf: store.fileURL, encoding: .utf8))
        try Data(text.utf8).write(to: store.fileURL)
        return (HistoryStore(folder: store.fileURL.deletingLastPathComponent()), text)
    }

    @Test func onlyBadEntriesAreSkipped() throws {
        var tricky = item(1, pinned: true)
        tricky.originalName = #"a "{[ \ ]}" б.png"#
        let (store, text) = try damaged([tricky, item(2), item(3)]) {
            // A number instead of the name in the second one.
            $0.replacingOccurrences(of: "\"s2.png\"", with: "2")
        }
        let folder = store.fileURL.deletingLastPathComponent()
        defer { try? FileManager.default.removeItem(at: folder) }
        let loaded = store.load()
        #expect(loaded.map(\.originalName) == [tricky.originalName, "s3.png"] && loaded.first?.isPinned == true)
        guard case let .damaged(lost, copy)? = store.problem else { Issue.record("no problem: \(String(describing: store.problem))"); return }
        #expect(lost == 1)
        #expect(try String(contentsOf: copy, encoding: .utf8) == text)
        store.save(loaded)
        store.flush()
        #expect(try copies(folder) == [text])
        let next = HistoryStore(folder: folder)
        #expect(next.load().count == 2 && next.problem == nil)
    }

    /// The Mac was switched off while the file was written.
    @Test func cutFile() throws {
        let (store, text) = try damaged([item(1), item(2), item(3)]) { String($0.dropLast(40)) }
        defer { try? FileManager.default.removeItem(at: store.fileURL.deletingLastPathComponent()) }
        #expect(store.load().map(\.originalName) == ["s1.png", "s2.png"])
        #expect(try copies(store.fileURL.deletingLastPathComponent()) == [text])
    }

    /// An earlier copy may be the only one with the lost entries.
    @Test func everyDamageHasItsOwnCopy() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        for text in ["[{first", "[{second", "[{second"] {
            let store = HistoryStore(folder: folder)
            try Data(text.utf8).write(to: store.fileURL)
            _ = store.load()
        }
        #expect(Set(try copies(folder)) == ["[{first", "[{second"])
        #expect(try copies(folder).count == 2, "the same damage is copied once")
    }

    @Test func unreadableFileIsNotReplaced() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = HistoryStore(folder: folder)
        store.save([item(1)])
        store.flush()
        let before = try Data(contentsOf: store.fileURL)
        chmod(store.fileURL.path, 0)
        #expect(store.load().isEmpty && store.problem == .unreadable)
        store.save([item(2)])
        store.flush()
        chmod(store.fileURL.path, 0o644)
        #expect(try Data(contentsOf: store.fileURL) == before)
    }

    /// The damaged file can't be copied: it stays, and what could be read is still shown.
    @Test func noCopyNoOverwrite() throws {
        let (store, text) = try damaged([item(1), item(2)]) { String($0.dropLast(40)) }
        let folder = store.fileURL.deletingLastPathComponent()
        chmod(folder.path, 0o555)
        defer { chmod(folder.path, 0o755); try? FileManager.default.removeItem(at: folder) }
        #expect(store.load().count == 1 && store.problem == .unreadable)
        chmod(folder.path, 0o755)
        store.save([])
        store.flush()
        #expect(try String(contentsOf: store.fileURL, encoding: .utf8) == text)
    }

    @Test func noFileIsNotAProblem() throws {
        let store = HistoryStore(folder: try temporaryFolder())
        #expect(store.load().isEmpty && store.problem == nil)
    }

    /// A deleted file leaves the history, an unreachable folder doesn't empty it.
    @Test func onlyDeletedFilesAreMissing() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        var here = item(1), deleted = item(2), away = item(3)
        here.currentURL = folder.appendingPathComponent("here.png")
        try Data().write(to: here.currentURL)
        deleted.currentURL = folder.appendingPathComponent("deleted.png")
        away.currentURL = folder.appendingPathComponent("moved folder/away.png")
        #expect(AppState.missingItems(in: [here, deleted, away]) == [deleted.id])
        // No access to the folder: nothing in it counts as deleted.
        chmod(folder.path, 0)
        defer { chmod(folder.path, 0o755) }
        #expect(AppState.missingItems(in: [here, deleted]).isEmpty)
    }

    @Test func renameChangesOnlyLetterCase() throws {
        let folder = try temporaryFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("report.png")
        try Data().write(to: url)
        #expect(try FileOrganizer.rename(url, toBase: "Report").lastPathComponent == "Report.png")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["Report.png"])
    }
}
