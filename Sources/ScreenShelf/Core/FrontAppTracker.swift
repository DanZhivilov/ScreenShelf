import AppKit

/// Помнит последнее «нормальное» активное приложение (без системных процессов скриншотов).
@MainActor
final class FrontAppTracker {
    static let shared = FrontAppTracker()

    private(set) var current: AppInfo?
    private var observer: NSObjectProtocol?

    private let ignored: Set<String> = [
        "com.apple.screencaptureui",
        "com.apple.screenshot.launcher",
        "com.apple.Screenshot",
        "com.apple.systemuiserver",
        "com.apple.loginwindow",
        "com.apple.dock",
        "com.apple.controlcenter",
        "com.apple.notificationcenterui",
        "com.apple.Spotlight",
        "com.daniil.screenshelf",
    ]

    func start() {
        guard observer == nil else { return }
        record(NSWorkspace.shared.frontmostApplication)
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                self?.record(app)
            }
        }
    }

    private func record(_ app: NSRunningApplication?) {
        guard let app, let bundleID = app.bundleIdentifier, !ignored.contains(bundleID) else { return }
        current = AppInfo(short: AppNames.short(bundleID: bundleID, name: app.localizedName), bundleID: bundleID)
    }
}
