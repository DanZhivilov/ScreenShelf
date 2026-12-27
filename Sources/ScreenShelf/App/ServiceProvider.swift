import AppKit

/// Finder items: right-click an image → Services → ScreenShelf.
/// Declared in Info.plist (NSServices); macOS calls these methods on the main thread.
final class ServiceProvider: NSObject {
    static let shared = ServiceProvider()

    private static func fileURLs(_ pboard: NSPasteboard) -> [URL] {
        let objects = pboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        ) as? [URL]
        return objects ?? []
    }

    @objc func redactFiles(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let urls = Self.fileURLs(pboard)
        MainActor.assumeIsolated { AppState.shared.redactFromService(urls) }
    }

    @objc func addToShelf(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let urls = Self.fileURLs(pboard)
        MainActor.assumeIsolated {
            AppState.shared.addDropped(urls)
            AppState.shared.shelf.show()
        }
    }

    @objc func floatFiles(_ pboard: NSPasteboard, userData: String, error: AutoreleasingUnsafeMutablePointer<NSString>) {
        let urls = Self.fileURLs(pboard)
        MainActor.assumeIsolated {
            let opened = urls.prefix(6).filter { FloatingShotController.shared.show($0) }.count
            guard opened < urls.count else { return }
            AppState.shared.shelf.showToast(Phrase("Поверх окон: \(opened) из \(urls.count)", "On top: \(opened) of \(urls.count)"),
                                            symbol: "exclamationmark.circle", details: urls.count > 6
                ? Phrase("За один раз открывается не больше 6 картинок", "Up to 6 pictures open at a time")
                : Phrase("Остальные не получилось открыть", "The others couldn’t be opened"))
        }
    }
}
