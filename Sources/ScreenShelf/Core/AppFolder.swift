import AppKit

/// Who is running: the installed app, a test build or unit tests.
/// Only the installed app may use the user's history and change macOS settings.
/// This is decided here and nowhere else, so other copies don't need any patches to be safe.
enum AppProfile {
    static let isReal = Bundle.main.bundleIdentifier == "com.daniil.screenshelf"

    /// The folder of a test build, from its Info.plist. See Support/test-build.sh.
    static let testFolder: URL? = isReal ? nil : (Bundle.main.object(forInfoDictionaryKey: "ScreenShelfTestFolder") as? String)
        .map { URL(fileURLWithPath: $0, isDirectory: true) }

    /// Unit tests don't show the shelf and leave the clipboard of the person who runs them alone.
    static let hasInterface = isReal || testFolder != nil
    /// A test build may have a clipboard of its own too: ScreenShelfTestPasteboard in its Info.plist.
    static let pasteboard: NSPasteboard = {
        if isReal { return .general }
        if let name = Bundle.main.object(forInfoDictionaryKey: "ScreenShelfTestPasteboard") as? String {
            return NSPasteboard(name: .init(name))
        }
        return hasInterface ? .general : NSPasteboard(name: .init("ScreenShelfTests"))
    }()

    /// A test build names copies here. The user's screenshots stay as they are.
    static let testScreenshots = testFolder?.appendingPathComponent("Screenshots", isDirectory: true)

    static func copiesForTesting(of files: [URL]) -> [URL] {
        guard let folder = testScreenshots else { return files }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return files.compactMap { file in
            let copy = FileOrganizer.uniqueURL(in: folder, base: file.deletingPathExtension().lastPathComponent, ext: file.pathExtension)
            return (try? FileManager.default.copyItem(at: file, to: copy)).map { copy }
        }
    }
}

/// Where the app keeps its own data: history and originals of edited screenshots.
enum AppFolder {
    static let url: URL = {
        let fm = FileManager.default
        let folder = if AppProfile.isReal {
            fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("ScreenShelf", isDirectory: true)
        } else if let folder = AppProfile.testFolder {
            folder.appendingPathComponent("Data", isDirectory: true)
        } else {
            fm.temporaryDirectory
                .appendingPathComponent("ScreenShelf-\(ProcessInfo.processInfo.processIdentifier)", isDirectory: true)
        }
        try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }()
}
