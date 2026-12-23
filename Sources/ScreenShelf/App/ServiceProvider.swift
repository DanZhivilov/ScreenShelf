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
            for url in urls.prefix(6) {
                FloatingShotController.shared.show(url)
            }
        }
    }
}
