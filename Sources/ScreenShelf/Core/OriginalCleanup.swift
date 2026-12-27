import Foundation

/// Originals are not blurred, so they go away with a deleted screenshot: when ScreenShelf quits, a day later
/// or at the next deletion. Only a screenshot that was deleted in ScreenShelf or is in the Trash counts as deleted.
/// If it simply can't be found, its original stays, and Settings show it.
extension EditBackup {
    /// Where the screenshot of an original is. Kept next to the original, so it works without the history.
    private struct Place: Codable {
        /// Follows the file when it is renamed or moved, even to the Trash, and needs no permissions.
        var bookmark: Data?
        /// Tells the file from another one that got its name.
        var fileNumber: UInt64
        var path: String
        /// In the Trash since then. Such originals wait to be erased.
        var deletedAt: Date?
    }

    private enum Location {
        case found(URL)
        /// Something is there, but it isn't clear whether it is the screenshot.
        case unclear
        case trashed
        case missing
    }

    enum Erase {
        /// Deleted more than a day ago.
        case overdue
        /// Everything that was waiting before this moment.
        case queued
        /// Also what is found in the Trash only now.
        case all
    }

    static let keepDeletedFor: TimeInterval = 24 * 60 * 60

    static func placeURL(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".place")
    }

    private static func place(of id: UUID) -> Place? {
        guard let data = try? Data(contentsOf: placeURL(for: id)) else { return nil }
        return try? JSONDecoder().decode(Place.self, from: data)
    }

    /// The folder of the screenshot.
    static func placeFolder(of id: UUID) -> URL? {
        place(of: id).map { URL(fileURLWithPath: $0.path).deletingLastPathComponent() }
    }

    private static func write(_ place: Place, for id: UUID) {
        try? JSONEncoder().encode(place).write(to: placeURL(for: id), options: .atomic)
    }

    /// Call when the screenshot gets a new place or a new file. Does nothing for screenshots without an original.
    static func remember(_ id: UUID, at file: URL, deletedAt: Date? = nil) {
        guard exists(id), let number = fileNumber(file.path) else { return }
        write(Place(bookmark: (try? file.bookmarkData()) ?? place(of: id)?.bookmark,
                    fileNumber: number, path: file.path, deletedAt: deletedAt), for: id)
    }

    /// Finds the screenshots of all originals and erases the originals of deleted ones.
    /// Returns originals whose screenshot can't be found.
    @discardableResult
    static func sweep(history: [HistoryItem], erase: Erase, now: Date = Date()) -> Set<UUID> {
        let ids = allIDs()
        guard !ids.isEmpty else { return [] }
        let items = Dictionary(history.filter { ids.contains($0.id) }.map { ($0.id, $0) }) { first, _ in first }
        let gone = AppState.missingItems(in: Array(items.values))
        var lost = Set<UUID>()

        for id in ids {
            /// Another screenshot has this file now.
            func isTaken(_ file: URL) -> Bool {
                let number = fileNumber(file.path)
                return history.contains { $0.id != id && fileNumber($0.currentURL.path) == number }
            }
            /// The file from the history, if it is surely this screenshot.
            let own = items[id].map(\.currentURL).flatMap { fileExists($0) && !isTaken($0) ? $0 : nil }

            guard var place = place(of: id) else {
                // Edits from 2.14.1 and earlier.
                if let own { remember(id, at: own) } else if items[id] == nil || gone.contains(id) { lost.insert(id) }
                continue
            }
            switch locate(place, isTaken: isTaken) {
            case let .found(file):
                if place.deletedAt != nil || place.path != file.path || place.fileNumber != fileNumber(file.path) {
                    remember(id, at: file)
                }
            case .unclear:
                break
            case .trashed:
                if let deletedAt = place.deletedAt {
                    if isDue(deletedAt, erase, now) { remove(id) }
                } else if erase == .all {
                    remove(id)
                } else {
                    place.deletedAt = now
                    write(place, for: id)
                }
            case .missing:
                if let deletedAt = place.deletedAt {
                    // It was in the Trash and isn't anywhere now: the Trash was emptied.
                    if !AppState.isOnDisconnectedDrive(URL(fileURLWithPath: place.path)), isDue(deletedAt, erase, now) {
                        remove(id)
                    }
                } else if let own {
                    remember(id, at: own)
                } else if let item = items[id], !gone.contains(id), !fileExists(item.currentURL) {
                    // Its drive is not connected or the folder can't be read: it will come back.
                } else {
                    lost.insert(id)
                }
            }
        }
        return lost
    }

    private static func isDue(_ deletedAt: Date, _ erase: Erase, _ now: Date) -> Bool {
        erase != .overdue || now.timeIntervalSince(deletedAt) >= keepDeletedFor
    }

    /// The original of a screenshot that has left the history and is back on the shelf.
    static func owner(of file: URL, besides known: Set<UUID>) -> UUID? {
        guard let number = fileNumber(file.path) else { return nil }
        lazy var contents = fingerprint(file)
        return allIDs().subtracting(known).first { id in
            guard let place = place(of: id) else { return false }
            switch locate(place, isTaken: { _ in false }) {
            case let .found(found): return fileNumber(found.path) == number
            // Moved to another drive: a new file with the same contents.
            case .missing: return contents != nil && savedFingerprint(id) == contents
            case .unclear, .trashed: return false
            }
        }
    }

    static func allIDs() -> Set<UUID> {
        Set(((try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []).compactMap(UUID.init(uuidString:)))
    }

    // MARK: Finding a file

    private static func locate(_ place: Place, isTaken: (URL) -> Bool) -> Location {
        func location(_ file: URL) -> Location { isInTrash(file) ? .trashed : .found(file) }
        var isStale = false
        let resolved = place.bookmark.flatMap {
            try? URL(resolvingBookmarkData: $0, options: [.withoutUI, .withoutMounting],
                     relativeTo: nil, bookmarkDataIsStale: &isStale)
        } ?? URL(fileURLWithPath: place.path)
        if fileNumber(resolved.path) == place.fileNumber { return location(resolved) }

        // A bookmark looks at the path first, so it may point to a new file with the old name.
        let isThere = fileExists(resolved)
        if let moved = path(ofFile: place.fileNumber, near: place.path) {
            let file = URL(fileURLWithPath: moved)
            return isThere && isInTrash(file) && !isTaken(resolved) ? .unclear : location(file)
        }
        // Another app has saved a new file over the old one.
        return isThere && !isTaken(resolved) ? location(resolved) : .missing
    }

    static func isInTrash(_ file: URL) -> Bool {
        file.pathComponents.contains { $0 == ".Trash" || $0 == ".Trashes" }
    }

    private static func fileNumber(_ path: String) -> UInt64? {
        var info = stat()
        return lstat(path, &info) == 0 ? UInt64(info.st_ino) : nil
    }

    /// Where the file with this number is now, on the drive of the given path.
    static func path(ofFile number: UInt64, near path: String) -> String? {
        var folder = stat()
        guard lstat((path as NSString).deletingLastPathComponent, &folder) == 0 else { return nil }
        var request = attrlist()
        request.bitmapcount = UInt16(ATTR_BIT_MAP_COUNT)
        request.commonattr = attrgroup_t(ATTR_CMN_FULLPATH)
        var reply = [UInt8](repeating: 0, count: 4 + MemoryLayout<attrreference_t>.size + Int(PATH_MAX))
        guard getattrlist("/.vol/\(folder.st_dev)/\(number)", &request, &reply, reply.count, 0) == 0 else { return nil }
        // The length of the reply, then a reference to the text: its offset is counted from the reference.
        let offset = 4 + reply.withUnsafeBytes { Int($0.loadUnaligned(fromByteOffset: 4, as: Int32.self)) }
        guard offset > 4, offset < reply.count else { return nil }
        return String(decoding: reply[offset...].prefix { $0 != 0 }, as: UTF8.self)
    }
}
