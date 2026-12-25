import Foundation

/// Where macOS saves screenshots and recordings (⌘⇧5 → Options → Save to).
/// Reads the settings, reports changes, and writes them only when the user picks a folder in ScreenShelf.
struct ScreencaptureSettings: Equatable, Sendable {
    var screenshots: URL
    var recordings: URL
    /// false: macOS sends screenshots to the clipboard or an app, so there are no files to pick up.
    var savesFiles: Bool

    /// Both folders without duplicates.
    var folders: [URL] {
        screenshots.standardizedFileURL.path == recordings.standardizedFileURL.path
            ? [screenshots] : [screenshots, recordings]
    }

    static let domain = "com.apple.screencapture"
    /// Newer macOS versions keep separate settings for screenshots and recordings.
    fileprivate static let keys = [
        "location", "location-screenshot", "location-screenrecording", "target", "target-screenshot",
    ]

    static func current() -> ScreencaptureSettings {
        guard let defaults = UserDefaults(suiteName: domain) else { return resolve { _ in nil } }
        return resolve { defaults.string(forKey: $0) }
    }

    static func resolve(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                        _ value: (String) -> String?) -> ScreencaptureSettings {
        func folder(_ key: String) -> URL {
            guard let raw = [value(key), value("location")].compactMap({ $0 }).first(where: { !$0.isEmpty }) else {
                return home.appendingPathComponent("Desktop", isDirectory: true)
            }
            if raw.hasPrefix("file://"), let url = URL(string: raw) { return url }
            if raw == "~" { return home }
            if raw.hasPrefix("~/") {
                return home.appendingPathComponent(String(raw.dropFirst(2)), isDirectory: true)
            }
            return URL(fileURLWithPath: raw, isDirectory: true)
        }
        let target = value("target-screenshot") ?? value("target") ?? "file"
        return ScreencaptureSettings(
            screenshots: folder("location-screenshot"),
            recordings: folder("location-screenrecording"),
            savesFiles: target == "file"
        )
    }

    /// Makes macOS save screenshots and recordings to this folder.
    static func save(to folder: URL) {
        guard AppProfile.isReal, let defaults = UserDefaults(suiteName: domain) else { return }
        let path = (folder.path as NSString).abbreviatingWithTildeInPath
        for key in ["location", "location-screenshot", "location-screenrecording"] {
            defaults.set(path, forKey: key)
        }
        saveAsFiles()
    }

    /// Makes macOS save screenshots as files again instead of sending them to the clipboard.
    static func saveAsFiles() {
        guard AppProfile.isReal, let defaults = UserDefaults(suiteName: domain) else { return }
        for key in ["target", "target-screenshot"] {
            defaults.set("file", forKey: key)
        }
    }

    /// The folder ScreenShelf offers to create.
    static var suggestedFolder: URL {
        let pictures = FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Pictures", isDirectory: true)
        return pictures.appendingPathComponent("Screenshots", isDirectory: true)
    }
}

/// Tells when screenshot settings change in macOS. The system sends the change itself, no polling.
final class ScreencaptureObserver: NSObject {
    private let defaults = UserDefaults(suiteName: ScreencaptureSettings.domain)
    private let onChange: @Sendable () -> Void

    init(onChange: @escaping @Sendable () -> Void) {
        self.onChange = onChange
        super.init()
        for key in ScreencaptureSettings.keys {
            defaults?.addObserver(self, forKeyPath: key, options: [], context: nil)
        }
    }

    deinit {
        for key in ScreencaptureSettings.keys {
            defaults?.removeObserver(self, forKeyPath: key)
        }
    }

    override func observeValue(forKeyPath keyPath: String?, of object: Any?,
                               change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        onChange()
    }
}

/// Why new screenshots can't reach ScreenShelf.
enum FolderProblem: Equatable, Sendable {
    case missing(URL)
    case denied(URL)
    case notSavedAsFiles

    /// Reads the folder for real: this is also when macOS asks for access. Can wait for the user's answer.
    static func check(_ folder: URL) -> FolderProblem? {
        do {
            _ = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            return nil
        } catch let error as CocoaError where error.code == .fileReadNoPermission {
            return .denied(folder)
        } catch {
            return .missing(folder)
        }
    }

    var title: Phrase {
        switch self {
        case .missing(let url):
            Phrase("Папка «\(url.lastPathComponent)» не найдена", "Can’t find the “\(url.lastPathComponent)” folder")
        case .denied(let url):
            Phrase("Нет доступа к папке «\(url.lastPathComponent)»", "No access to the “\(url.lastPathComponent)” folder")
        case .notSavedAsFiles:
            Phrase("Скрины не сохраняются в файлы", "Screenshots aren’t saved as files")
        }
    }

    var explanation: Phrase {
        switch self {
        case .missing:
            Phrase("macOS должна сохранять туда скрины, но папки нет: её удалили, переименовали или отключили диск. Выбери другую или создай новую.",
                   "macOS is set to save screenshots there, but the folder was deleted, renamed, or is on a disconnected drive. Choose another one or create a new one.")
        case .denied:
            Phrase("Без доступа ScreenShelf не видит новые скрины. Включи эту папку для ScreenShelf в настройках macOS или выбери другую.",
                   "Without access, ScreenShelf can’t see new screenshots. Turn this folder on for ScreenShelf in System Settings, or choose another one.")
        case .notSavedAsFiles:
            Phrase("Сейчас macOS отправляет их в буфер обмена или в другую программу, поэтому на полочку они не попадут.",
                   "macOS sends them to the clipboard or another app, so they won’t appear on the shelf.")
        }
    }
}
