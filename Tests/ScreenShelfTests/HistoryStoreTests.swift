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

    /// Tests must never see the history of the person who runs them.
    @Test func testsUseTheirOwnFolder() {
        #expect(!AppFolder.url.path.contains("Application Support"))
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
        let copy = folder.appendingPathComponent("history.damaged.json")
        #expect(try String(contentsOf: copy, encoding: .utf8) == "[{broken")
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
