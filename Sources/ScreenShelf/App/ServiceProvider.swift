import AppKit

/// Пункты в Finder: правый клик по картинке → «Службы» → ScreenShelf.
/// Описаны в Info.plist (NSServices); macOS вызывает эти методы на главном потоке.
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
            for url in urls.prefix(6) {
                FloatingShotController.shared.show(url)
            }
        }
    }
}
