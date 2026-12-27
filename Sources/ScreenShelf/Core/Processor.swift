import Foundation

enum Processor {
    /// Gives a new screenshot a meaningful name in the same folder.
    /// nil means the file is gone and there is nothing to process.
    static func process(_ job: Job) async -> HistoryItem? {
        let fm = FileManager.default
        let source = job.url
        let ext = source.pathExtension.lowercased()
        let isVideo = ext == "mov" || ext == "mp4"
        let originalName = source.lastPathComponent

        DebugLog.write("process start: \(ext)")
        let ready = await FileReadiness.waitUntilStable(source, isVideo: isVideo)
        DebugLog.write("ready: \(ready)")
        guard fm.fileExists(atPath: source.path) else { return nil }
        let date = (try? source.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? Date()

        guard ready else {
            Log.files.error("The file didn't finish saving")
            return failed(source, originalName: originalName, date: date, isVideo: isVideo,
                          reason: HistoryItem.unfinished.ru)
        }

        var lines: [OCRLine] = []
        var duration: Double?
        if isVideo {
            duration = await VideoInfo.duration(of: source)
        } else if !ProcessInfo.processInfo.isLowPowerModeEnabled {
            lines = await OCRService.recognize(url: source)
        }

        let screen = isVideo ? nil : await ScreenReader.read(source, lines: lines, windows: job.windows, frontApp: job.app)
        let app = screen?.app
        let text = lines.map(\.text).joined(separator: "\n")
        let category = Categorizer.categorize(
            CategoryInput(isVideo: isVideo, appShort: app?.short, bundleID: app?.bundleID, text: text)
        )
        DebugLog.write("ocr lines: \(lines.count), app: \(app?.short ?? "nil")")
        let base = Namer.baseName(
            NameInput(appShort: app?.short, subject: screen?.subject, date: date, isVideo: isVideo, duration: duration)
        )

        do {
            let renamed = try FileOrganizer.rename(source, toBase: base)
            Log.files.info("Renamed")
            return HistoryItem(
                originalName: originalName,
                currentURL: renamed,
                category: category,
                app: app?.short,
                date: date,
                isVideo: isVideo,
                duration: duration,
                searchText: searchable(text)
            )
        } catch {
            DebugLog.write("rename error: \(Log.code(error))")
            Log.files.error("Rename failed: \(Log.code(error), privacy: .public)")
            return failed(source, originalName: originalName, date: date, isVideo: isVideo,
                          reason: error.localizedDescription)
        }
    }

    /// Search text: no private data, a single line, up to 1500 characters.
    static func searchable(_ text: String) -> String? {
        let clean = Patterns.scrubbed(text)
            .split(whereSeparator: { $0.isWhitespace })
            .joined(separator: " ")
        guard !clean.isEmpty else { return nil }
        return String(clean.prefix(1500))
    }

    /// On error the file stays as is, with its original name.
    private static func failed(_ source: URL, originalName: String, date: Date,
                               isVideo: Bool, reason: String) -> HistoryItem {
        return HistoryItem(
            originalName: originalName,
            currentURL: source,
            category: .other,
            app: nil,
            date: date,
            isVideo: isVideo,
            duration: nil,
            failed: true,
            errorText: reason
        )
    }
}
