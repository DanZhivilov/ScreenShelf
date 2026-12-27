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

    enum Problem: Equatable {
        /// Some entries could not be read. The whole file as it was is in the copy.
        case damaged(lost: Int, copy: URL)
        /// The file is there but can't be read or copied. It is not replaced until the next launch.
        case unreadable
    }

    /// What went wrong in load().
    private(set) var problem: Problem?

    /// Skips only the entries that can't be read.
    func load() -> [HistoryItem] {
        problem = nil
        let data: Data
        do {
            data = try Data(contentsOf: fileURL)
        } catch {
            if (error as? CocoaError)?.code != .fileReadNoSuchFile { problem = .unreadable }
            return []
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let items = try? decoder.decode([HistoryItem].self, from: data) { return items }

        let entries = Self.entries(in: data)
        let items = entries.compactMap { try? decoder.decode(HistoryItem.self, from: $0) }
        // Before anything is saved over it.
        if let copy = try? keepCopy(of: data) {
            problem = .damaged(lost: entries.count - items.count, copy: copy)
        } else {
            problem = .unreadable
        }
        Log.files.error("History is damaged: \(entries.count - items.count) of \(entries.count) entries can't be read")
        return items
    }

    /// Named by date, so it never replaces an earlier copy.
    private func keepCopy(of data: Data) throws -> URL {
        let folder = fileURL.deletingLastPathComponent()
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        let known = names.filter { $0.hasPrefix("history.damaged") }.map(folder.appendingPathComponent)
        if let same = known.first(where: { (try? Data(contentsOf: $0)) == data }) { return same }
        let copy = FileOrganizer.uniqueURL(in: folder, base: "history.damaged-\(Namer.timestamp(Date()))", ext: "json")
        try data.write(to: copy, options: .atomic)
        return copy
    }

    /// The text of every entry of the list, also in a file that ends too early.
    private static func entries(in data: Data) -> [Data] {
        var entries: [Data] = [], start: Int?, depth = 0, inString = false, escaped = false
        for (index, byte) in data.enumerated() {
            if inString {
                if escaped { escaped = false } else if byte == UInt8(ascii: "\\") { escaped = true } else if byte == UInt8(ascii: "\"") { inString = false }
                continue
            }
            switch byte {
            case UInt8(ascii: "\""):
                inString = true
            case UInt8(ascii: "{"):
                if depth == 0 { start = index }
                depth += 1
            case UInt8(ascii: "}") where depth > 0:
                depth -= 1
                if depth == 0, let first = start {
                    entries.append(data[data.startIndex + first...data.startIndex + index])
                    start = nil
                }
            default:
                break
            }
        }
        // The last one was cut.
        if let start { entries.append(data[(data.startIndex + start)...]) }
        return entries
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
        guard problem != .unreadable else { return }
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
