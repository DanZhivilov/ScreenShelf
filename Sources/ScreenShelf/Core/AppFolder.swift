import Foundation

/// Where the app keeps its own data: history and originals of edited screenshots.
enum AppFolder {
    /// Only the real app uses the real folder. Tests and other builds get a temporary one,
    /// so they can never read or overwrite the user's history.
    static let url: URL = {
        let fm = FileManager.default
        let folder = Bundle.main.bundleIdentifier == "com.daniil.screenshelf"
            ? fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("ScreenShelf", isDirectory: true)
            : fm.temporaryDirectory
                .appendingPathComponent("ScreenShelf-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()
}
