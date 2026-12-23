import Foundation

struct HistoryStore {
    static let limit = 50

    let fileURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ScreenShelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        return base.appendingPathComponent("history.json")
    }()

    func load() -> [HistoryItem] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? decoder.decode([HistoryItem].self, from: data)) ?? []
    }

    /// The last `limit` regular screenshots plus all pinned ones (which the limit never pushes out).
    static func trimmed(_ items: [HistoryItem]) -> [HistoryItem] {
        var unpinned = 0
        return items.filter { item in
            if item.isPinned { return true }
            unpinned += 1
            return unpinned <= limit
        }
    }

    func save(_ items: [HistoryItem]) {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        guard let data = try? encoder.encode(Self.trimmed(items)) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }
}
