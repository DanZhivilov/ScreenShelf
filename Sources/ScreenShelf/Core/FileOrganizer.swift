import Foundation

enum FileOrganizer {
    private static var fm: FileManager { .default }

    static func ensureStructure(root: URL) throws {
        for dir in [root, root.appendingPathComponent("_inbox"), root.appendingPathComponent("_failed")] {
            try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        }
    }

    private static let monthFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM"
        return formatter
    }()

    static func destinationDir(root: URL, date: Date, category: Category) -> URL {
        root.appendingPathComponent(monthFormatter.string(from: date), isDirectory: true)
            .appendingPathComponent(category.rawValue, isDirectory: true)
    }

    static let archiveName = Phrase("Архив ScreenShelf", "ScreenShelf Archive")

    /// Archive folder inside the screenshot folder. An existing one is reused in any language,
    /// so switching languages doesn't split the archive in two.
    static func archiveFolder(in root: URL, language: AppLanguage) -> URL {
        let candidates = [archiveName.ru, archiveName.en].map { root.appendingPathComponent($0, isDirectory: true) }
        return candidates.first { fm.fileExists(atPath: $0.path) }
            ?? root.appendingPathComponent(archiveName.text(in: language), isDirectory: true)
    }

    static func uniqueURL(in dir: URL, base: String, ext: String) -> URL {
        func make(_ name: String) -> URL {
            ext.isEmpty ? dir.appendingPathComponent(name) : dir.appendingPathComponent(name).appendingPathExtension(ext)
        }
        var candidate = make(base)
        var n = 2
        while fm.fileExists(atPath: candidate.path) {
            candidate = make("\(base)-\(n)")
            n += 1
        }
        return candidate
    }

    @discardableResult
    static func move(_ source: URL, toDir dir: URL, base: String) throws -> URL {
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let destination = uniqueURL(in: dir, base: base, ext: source.pathExtension)
        try fm.moveItem(at: source, to: destination)
        return destination
    }

    static func moveToFailed(_ source: URL, root: URL) -> URL? {
        try? move(source, toDir: root.appendingPathComponent("_failed"),
                  base: source.deletingPathExtension().lastPathComponent)
    }

    static func rename(_ url: URL, toBase base: String) throws -> URL {
        let folder = url.deletingLastPathComponent()
        let ext = url.pathExtension
        // Only the letter case changes: the "taken" name is this very file.
        let sameFile = url.deletingPathExtension().lastPathComponent.lowercased() == base.lowercased()
        let destination = sameFile
            ? folder.appendingPathComponent(ext.isEmpty ? base : "\(base).\(ext)")
            : uniqueURL(in: folder, base: base, ext: ext)
        try fm.moveItem(at: url, to: destination)
        return destination
    }
}
