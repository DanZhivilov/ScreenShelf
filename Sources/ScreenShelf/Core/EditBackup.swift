import CoreGraphics
import CryptoKit
import Foundation

/// What to edit: the image without our edits, the edits themselves and the file as it was at that moment.
struct EditSource: Equatable, Sendable {
    let url: URL
    /// nil: the file itself is the image to edit.
    let document: EditDocument?
    /// Contents of the screenshot file, to notice that another app has changed it since.
    let fingerprint: String
}

/// Originals from before the first edit plus the edit "project", to restore or continue later.
///
/// Another app may change a screenshot between our edits. Then its version becomes the new base:
/// our earlier edits are already a part of the picture. The first original stays untouched.
enum EditBackup {
    enum Failure: Error {
        /// The file is not the one that was read: writing would lose someone's changes.
        case changedOutside
    }

    static var directory: URL {
        AppFolder.url.appendingPathComponent("Originals", isDirectory: true)
    }

    private static func url(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString)
    }

    /// The version from another app that the current edits are made on. Most screenshots don't have it.
    private static func baseURL(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".base")
    }

    private static func documentURL(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".json")
    }

    private static func fingerprintURL(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".sha256")
    }

    static func fileExists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    static func exists(_ id: UUID) -> Bool { fileExists(url(for: id)) }

    // MARK: Changes from other apps

    static func fingerprint(_ file: URL) -> String? {
        guard let data = try? Data(contentsOf: file, options: .mappedIfSafe) else { return nil }
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Contents of the screenshot after our last save.
    static func savedFingerprint(_ id: UUID) -> String? {
        try? String(contentsOf: fingerprintURL(for: id), encoding: .utf8)
    }

    /// The file is exactly what our last save has left.
    private static func isOurs(_ id: UUID, _ file: URL, fingerprint: String) -> Bool {
        if let saved = savedFingerprint(id) {
            return saved == fingerprint
        }
        // Edits from 2.14 and earlier have no fingerprint. The edits were saved right after the file,
        // so a file with a later date (or a much earlier one) comes from another app.
        guard let edits = modified(documentURL(for: id)), let written = modified(file) else { return false }
        return written <= edits && edits.timeIntervalSince(written) < 10
    }

    private static func modified(_ url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// An edited screenshot was changed by another app after our last save.
    static func isChangedOutside(_ id: UUID, _ file: URL) -> Bool {
        guard exists(id), let source = source(id, file) else { return false }
        return source.document == nil
    }

    // MARK: Edit

    /// Our edits can be continued only while the file is ours. Otherwise the file itself is the base.
    static func source(_ id: UUID, _ file: URL) -> EditSource? {
        guard let fingerprint = fingerprint(file) else { return nil }
        if exists(id), var document = loadDocument(id), isOurs(id, file, fingerprint: fingerprint) {
            let base = baseURL(for: id), picture = fileExists(base) ? base : url(for: id)
            if document.upright != true, let orientation = ImageOrientation(of: picture) {
                document = orientation.upright(document)
            }
            return EditSource(url: picture, document: document, fingerprint: fingerprint)
        }
        return EditSource(url: file, document: nil, fingerprint: fingerprint)
    }

    /// Writes the edited image over the file. The version being replaced is kept if it isn't ours.
    static func save(_ image: CGImage, document: EditDocument, id: UUID, over file: URL,
                     source: EditSource, properties: [CFString: Any]) throws {
        guard fingerprint(file) == source.fingerprint else { throw Failure.changedOutside }
        let isFirst = !exists(id)
        if isFirst {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            removeProject(id)
            try copy(file, to: url(for: id))
        } else if source.document == nil {
            // The old edits don't belong to the new base, so they go first.
            try copy(file, to: baseURL(for: id)) {
                try? FileManager.default.removeItem(at: documentURL(for: id))
                try? FileManager.default.removeItem(at: fingerprintURL(for: id))
            }
        }
        var written: String?
        do {
            try EditorRenderer.write(image, over: file, sourceProperties: properties) { temp in
                written = fingerprint(temp)
                // Rendering takes a while, so check right before the replace.
                guard fingerprint(file) == source.fingerprint else { throw Failure.changedOutside }
            }
        } catch {
            if isFirst { remove(id) }
            throw error
        }
        remember(id, at: file)
        var document = document
        document.upright = true
        // If any of this fails, the file no longer matches the record and becomes a base itself.
        guard let data = try? JSONEncoder().encode(document),
              (try? data.write(to: documentURL(for: id), options: .atomic)) != nil else { return }
        try? Data((written ?? "").utf8).write(to: fingerprintURL(for: id), options: .atomic)
    }

    /// Never leaves half a copy, even on a full disk.
    private static func copy(_ file: URL, to destination: URL, beforeReplace: () -> Void = {}) throws {
        let temp = directory.appendingPathComponent("\(copyPrefix)\(UUID().uuidString)")
        do {
            try FileManager.default.copyItem(at: file, to: temp)
            beforeReplace()
            guard rename(temp.path, destination.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
    }

    private static func loadDocument(_ id: UUID) -> EditDocument? {
        guard let data = try? Data(contentsOf: documentURL(for: id)) else { return nil }
        return try? JSONDecoder().decode(EditDocument.self, from: data)
    }

    // MARK: Restore

    /// Puts back the version from before our edits. If it came from another app, the first original
    /// stays for the next time. If the file was changed after our edits, goes to the first original:
    /// ask the user before that (see isChangedOutside). expecting is the file they agreed to replace.
    static func restore(_ id: UUID, to file: URL, expecting: String?) throws {
        let base = baseURL(for: id)
        let toBase = fileExists(base) && !isChangedOutside(id, file)
        let temp = file.deletingLastPathComponent()
            .appendingPathComponent("\(restorePrefix)\(id.uuidString)-\(UUID().uuidString)")
            .appendingPathExtension(file.pathExtension)
        do {
            try FileManager.default.copyItem(at: toBase ? base : url(for: id), to: temp)
            guard fingerprint(file) == expecting else { throw Failure.changedOutside }
            _ = try FileManager.default.replaceItemAt(file, withItemAt: temp)
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
        if toBase {
            removeProject(id)
            remember(id, at: file)
        } else {
            remove(id)
        }
    }

    /// Nothing of the open picture stays. If something can't be erased, the original still exists,
    /// so nobody takes it for deleted, and the next check tries again.
    static func remove(_ id: UUID) {
        if let folder = placeFolder(of: id) { removeFiles(in: folder, prefix: "\(restorePrefix)\(id.uuidString)") }
        removeProject(id)
        guard !fileExists(baseURL(for: id)) else { return }
        // The place goes last: if the original can't be erased now, the next check tries again.
        try? FileManager.default.removeItem(at: url(for: id))
        if !exists(id) { try? FileManager.default.removeItem(at: placeURL(for: id)) }
    }

    private static let copyPrefix = ".copy-", restorePrefix = ".screenshelf-restore-"

    /// Temporary copies of originals, left if ScreenShelf or the Mac stopped in the middle of saving or reverting.
    /// Only at launch: nothing is being copied yet.
    static func removeUnfinishedCopies() {
        removeFiles(in: directory, prefix: copyPrefix)
        for folder in Set(allIDs().compactMap(placeFolder)) { removeFiles(in: folder, prefix: restorePrefix) }
    }

    private static func removeFiles(in folder: URL, prefix: String) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix(prefix) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    /// Everything except the first original.
    private static func removeProject(_ id: UUID) {
        for url in [fingerprintURL(for: id), documentURL(for: id), baseURL(for: id)] {
            try? FileManager.default.removeItem(at: url)
        }
    }
}
