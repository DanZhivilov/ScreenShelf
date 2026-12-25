import Foundation

/// The history on disk. Writes happen in the background, one after another, so the interface never waits.
final class HistoryStore: @unchecked Sendable {
    /// Enough for months of screenshots, and search still answers instantly.
    static let limit = 1000

    let fileURL: URL
    private let queue = DispatchQueue(label: "history", qos: .utility)

    init(folder: URL = AppFolder.url) {
        fileURL = folder.appendingPathComponent("history.json")
    }

    func load() -> [HistoryItem] {
        guard let data = try? Data(contentsOf: fileURL) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let items = try? decoder.decode([HistoryItem].self, from: data) { return items }
        // Never overwrite a file we couldn't read: keep a copy next to it.
        let copy = fileURL.deletingPathExtension().appendingPathExtension("damaged.json")
        try? FileManager.default.removeItem(at: copy)
        try? FileManager.default.copyItem(at: fileURL, to: copy)
        Log.files.error("History can't be read, a copy is kept")
        return []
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
        queue.async { [fileURL] in
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            guard let data = try? encoder.encode(Self.trimmed(items)) else { return }
            try? data.write(to: fileURL, options: .atomic)
        }
    }

    /// Waits until everything is on disk. Called before the app quits.
    func flush() { queue.sync {} }
}
