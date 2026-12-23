import Foundation

/// Watches the screenshot folder through file system events (no polling).
/// Reacts only to new files with standard macOS names.
@MainActor
final class InboxWatcher {
    static let supported: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "mov", "mp4"]
    static let systemPrefixes = [
        "снимок экрана", "запись экрана", "screenshot", "screen shot", "screen recording",
    ]
    /// Our own English names: screenshot-2026-…. macOS puts a space or a dot after the word, not a hyphen.
    /// Without this check we would treat our own files as new screenshots and rename them in a loop.
    static let ownPrefix = Namer.fallbackApp.en + "-"

    private let url: URL
    private let onNewFiles: ([URL]) -> Void
    private let onMissing: () -> Void
    private var source: DispatchSourceFileSystemObject?
    private var known = Set<String>()

    init(url: URL, onNewFiles: @escaping ([URL]) -> Void, onMissing: @escaping () -> Void) {
        self.url = url
        self.onNewFiles = onNewFiles
        self.onMissing = onMissing
    }

    @discardableResult
    func start() -> Bool {
        stop()
        let fd = open(url.path, O_EVTONLY)
        DebugLog.write("open fd=\(fd) errno=\(errno) path=\(url.path)")
        guard fd >= 0 else {
            Log.watcher.error("Cannot open folder for watching")
            return false
        }
        let src = DispatchSource.makeFileSystemObjectSource(
            fileDescriptor: fd,
            eventMask: [.write, .delete, .rename],
            queue: .main
        )
        src.setEventHandler { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                let events = self.source?.data ?? []
                DebugLog.write("fs event raw=\(events.rawValue)")
                if events.contains(.delete) || events.contains(.rename) {
                    self.stop()
                    self.onMissing()
                    return
                }
                self.scan()
            }
        }
        src.setCancelHandler {
            close(fd)
        }
        source = src
        src.resume()
        // Leave existing files alone, handle only new ones.
        known = Set(Self.candidates(in: url).map(\.lastPathComponent))
        DebugLog.write("initial known: \(known.count)")
        return true
    }

    func stop() {
        source?.cancel()
        source = nil
    }

    private func scan() {
        let all = (try? FileManager.default.contentsOfDirectory(atPath: url.path)) ?? []
        let recent = all.filter { !$0.hasPrefix(".") }.sorted().suffix(5)
        DebugLog.write("scan: \(all.count) items, sample: \(Array(recent).map { $0.debugDescription })")
        let files = Self.candidates(in: url)
        DebugLog.write("candidates: \(files.count), known: \(known.count)")
        let newFiles = files.filter { !known.contains($0.lastPathComponent) }
        known = Set(files.map(\.lastPathComponent))
        if !newFiles.isEmpty {
            onNewFiles(newFiles)
        }
    }

    static func isSystemCapture(_ url: URL) -> Bool {
        let name = url.lastPathComponent.lowercased()
        guard !name.hasPrefix("."), supported.contains(url.pathExtension.lowercased()) else { return false }
        guard !name.hasPrefix(ownPrefix) else { return false }
        return systemPrefixes.contains { name.hasPrefix($0) }
    }

    static func candidates(in dir: URL) -> [URL] {
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: dir,
            includingPropertiesForKeys: [.creationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return items
            .filter(isSystemCapture)
            .sorted { creationDate($0) < creationDate($1) }
    }

    private static func creationDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
    }
}
