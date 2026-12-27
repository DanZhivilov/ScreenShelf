import Foundation

/// Watches a screenshot folder through file system events (no polling).
/// Reacts only to new files made by the macOS screenshot tool, in any system language.
@MainActor
final class InboxWatcher {
    nonisolated static let supported: Set<String> = ["png", "jpg", "jpeg", "heic", "tiff", "mov", "mp4"]

    /// macOS marks its screenshots with this attribute, whatever the file is called.
    nonisolated static let captureMarker = "com.apple.metadata:kMDItemIsScreenCapture"

    /// Names macOS gives to screenshots and recordings in its languages (from screencaptureui).
    /// A fallback for files without the marker, for example on drives that don't keep attributes.
    nonisolated static let systemPrefixes: [String] = [
        "Screenshot", "Screen Shot", "Screen Recording",
        "Снимок экрана", "Запись экрана", "Знімок екрана", "Запис екрана",
        "Bildschirmfoto", "Bildschirmaufnahme",
        "Capture d’écran", "Enregistrement de l’écran", "Enregistrement d’écran",
        "Captura de pantalla", "Grabación de pantalla", "Gravació de pantalla",
        "Captura de Tela", "Gravação de Tela", "Captura de ecrã", "Gravação do ecrã",
        "Registrazione schermo", "Captură de ecran", "Înregistrare ecran",
        "Ekran Resmi", "Ekran Kaydı", "Képernyőfotó", "Képernyőfelvétel",
        "Näyttökuva", "Näyttötallennus", "Posnetek zaslona", "Snemanje zaslona",
        "Scherm\u{AD}afbeelding", "Schermafbeelding", "Schermopname",
        "Skjermbilde", "Skjermopptak", "Skärmavbild", "Skärminspelning", "Skærmbillede", "Skærmoptagelse",
        "Slika zaslona", "Snimka zaslona", "Snímek obrazovky", "Snímka obrazovky", "Záznam obrazovky",
        "Tangkapan Layar", "Perekaman Layar", "Tangkapan Skrin", "Rakaman Skrin",
        "Zrzut ekranu", "Nagranie z ekranu", "Στιγμιότυπο οθόνης", "Εγγραφή οθόνης",
        "צילום מסך", "הקלטת מסך", "لقطة الشاشة", "تسجيل الشاشة", "स्क्रीनशॉट", "स्क्रीन रिकॉर्डिंग",
        "ภาพถ่ายหน้าจอ", "การบันทึกหน้าจอ", "Ảnh màn hình", "Ghi Màn hình",
        "スクリーンショット", "画面収録", "截屏", "录屏", "截圖", "螢幕截圖", "螢幕錄影", "螢幕錄製",
        "스크린샷", "화면 기록",
    ].map { $0.lowercased() }

    /// Our own English names: screenshot-2026-…. macOS puts a space or a dot after the word, not a hyphen.
    nonisolated static let ownPrefix = Namer.fallbackApp.en + "-"

    /// A file counts as new only this long after it was saved. The marker and the name from macOS survive moving
    /// and copying, so an old screenshot moved into the folder must not be renamed.
    nonisolated static let freshness: TimeInterval = 10 * 60
    /// macOS may add the marker a moment after the file appears, and that sends no folder event.
    private static let recheckDelays: [Double] = [0.4, 1.5, 4]

    private let url: URL
    private let isKnown: (URL) -> Bool
    private let onNewFiles: ([URL]) -> Void
    private let onMissing: () -> Void
    private let onChange: () -> Void
    private var source: DispatchSourceFileSystemObject?
    /// Files already handled, by file number: it stays the same when a file is renamed,
    /// so we never take our own renamed screenshot for a new one.
    private var seen = Set<UInt64>()
    /// Unclear files and how many times they were rechecked.
    private var unclear: [UInt64: Int] = [:]

    /// isKnown: the file is already in the history (editing replaces the file, so its number changes).
    init(url: URL, isKnown: @escaping (URL) -> Bool,
         onNewFiles: @escaping ([URL]) -> Void, onMissing: @escaping () -> Void, onChange: @escaping () -> Void = {}) {
        self.url = url
        self.isKnown = isKnown
        self.onNewFiles = onNewFiles
        self.onMissing = onMissing
        self.onChange = onChange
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
                // Before the search for new files: a renamed one is known by its new name then.
                self.onChange()
                self.scan()
            }
        }
        src.setCancelHandler {
            close(fd)
        }
        source = src
        src.resume()
        // Leave existing files alone, handle only new ones.
        seen = Set(Self.mediaFiles(in: url).compactMap(Self.fileNumber))
        unclear = [:]
        DebugLog.write("initial seen: \(seen.count)")
        return true
    }

    func stop() {
        source?.cancel()
        source = nil
    }

    private func scan() {
        guard source != nil else { return }
        var fresh: [URL] = []
        var nextDelay: Double?
        var stillUnclear: [UInt64: Int] = [:]
        for file in Self.mediaFiles(in: url) {
            guard let number = Self.fileNumber(file), !seen.contains(number) else { continue }
            if isKnown(file) {
                seen.insert(number)
            } else if Self.isCapture(file) {
                seen.insert(number)
                fresh.append(file)
            } else {
                let attempts = unclear[number] ?? 0
                if attempts < Self.recheckDelays.count, Self.isFresh(file) {
                    stillUnclear[number] = attempts + 1
                    nextDelay = min(nextDelay ?? .infinity, Self.recheckDelays[attempts])
                } else {
                    seen.insert(number)
                }
            }
        }
        unclear = stillUnclear
        if let nextDelay {
            DispatchQueue.main.asyncAfter(deadline: .now() + nextDelay) { [weak self] in
                MainActor.assumeIsolated { self?.scan() }
            }
        }
        DebugLog.write("scan: \(fresh.count) new, \(unclear.count) unclear")
        if !fresh.isEmpty {
            onNewFiles(fresh.sorted { Self.creationDate($0) < Self.creationDate($1) })
        }
    }

    // MARK: What is a screenshot

    nonisolated static func isCapture(_ url: URL, now: Date = Date()) -> Bool {
        (isSystemCapture(url) || (isMedia(url) && hasMarker(url))) && isFresh(url, now: now)
    }

    /// By name only.
    nonisolated static func isSystemCapture(_ url: URL) -> Bool {
        guard isMedia(url) else { return false }
        let name = url.lastPathComponent.lowercased()
        guard !name.hasPrefix(ownPrefix) else { return false }
        return systemPrefixes.contains { name.hasPrefix($0) }
    }

    nonisolated static func hasMarker(_ url: URL) -> Bool {
        getxattr(url.path, captureMarker, nil, 0, 0, 0) >= 0
    }

    /// A long recording is created well before it is saved, so its modification date matters too.
    /// For a screenshot it doesn't: an old one changes when it is marked up in another app.
    nonisolated static func isFresh(_ url: URL, now: Date = Date()) -> Bool {
        let values = try? url.resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        let modified = values?.contentModificationDate ?? .distantPast
        // Some drives don't keep the creation date and give a very old one instead.
        let created = values?.creationDate.flatMap { $0.timeIntervalSince1970 > 86400 ? $0 : nil } ?? modified
        let isRecording = ["mov", "mp4"].contains(url.pathExtension.lowercased())
        return now.timeIntervalSince(isRecording ? max(created, modified) : created) < freshness
    }

    nonisolated private static func isMedia(_ url: URL) -> Bool {
        !url.lastPathComponent.hasPrefix(".") && supported.contains(url.pathExtension.lowercased())
    }

    nonisolated private static func mediaFiles(in dir: URL) -> [URL] {
        ((try? FileManager.default.contentsOfDirectory(
            at: dir, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]
        )) ?? []).filter(isMedia)
    }

    nonisolated private static func fileNumber(_ url: URL) -> UInt64? {
        var info = stat()
        return lstat(url.path, &info) == 0 ? UInt64(info.st_ino) : nil
    }

    nonisolated private static func creationDate(_ url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
    }
}
