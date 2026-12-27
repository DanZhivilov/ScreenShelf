import Foundation

/// Tells a file from all others, whatever it is called now. Finds a screenshot renamed or moved in Finder
/// without watching it, and never takes another file with the same name for it.
struct FileMark: Codable, Hashable, Sendable {
    private let number: UInt64
    /// Nanoseconds. Some drives give the number of a deleted file to a new one.
    private let created: Int64

    enum Place: Equatable {
        case found(URL)
        case trashed
        /// Another app may be saving it right now.
        case unclear
        case missing
    }

    /// nil if there is no file.
    init?(_ file: URL) {
        var info = stat()
        guard lstat(file.path, &info) == 0 else { return nil }
        number = UInt64(info.st_ino)
        created = Int64(info.st_birthtimespec.tv_sec) * 1_000_000_000 + Int64(info.st_birthtimespec.tv_nsec)
    }

    /// Where the file is now, if it has not left its drive.
    func locate(from old: URL) -> Place {
        // Its folder may have been renamed too.
        var folder = old.deletingLastPathComponent()
        while folder.path != "/", !FileManager.default.fileExists(atPath: folder.path) { folder.deleteLastPathComponent() }
        guard let path = EditBackup.path(ofFile: number, near: folder.appendingPathComponent("file").path) else { return .missing }
        let file = URL(fileURLWithPath: path)
        guard FileMark(file) == self else { return .missing }
        if EditBackup.isInTrash(file) { return .trashed }
        // While a file is replaced, its old version stays for a moment under a temporary name.
        let isTemporary = file.lastPathComponent.hasPrefix(".") || file.pathComponents.contains { $0 == "TemporaryItems" || $0.contains(".sb-") }
        return isTemporary ? .unclear : .found(file)
    }
}
