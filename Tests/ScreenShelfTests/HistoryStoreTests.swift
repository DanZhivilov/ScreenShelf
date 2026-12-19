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
        items.append(item(999, pinned: true))
        let trimmed = HistoryStore.trimmed(items)
        #expect(trimmed.count == HistoryStore.limit + 1)
        #expect(trimmed.contains { $0.originalName == "s999.png" })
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
}
