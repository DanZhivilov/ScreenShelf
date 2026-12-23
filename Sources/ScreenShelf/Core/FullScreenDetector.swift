import AppKit
import CoreGraphics

/// Whether an app is in full screen (video, presentation, game).
/// Checked once when a screenshot is taken, no polling. Only window sizes are needed,
/// and macOS provides them without the Screen Recording permission.
enum FullScreenDetector {
    static func isFullScreen(bundleID: String?) -> Bool {
        guard let bundleID,
              let pid = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                  .first?.processIdentifier,
              let windows = CGWindowListCopyWindowInfo(
                  [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID
              ) as? [[String: Any]]
        else { return false }

        let screenSizes = NSScreen.screens.map(\.frame.size)
        return windows.contains { info in
            guard (info[kCGWindowOwnerPID as String] as? Int) == Int(pid),
                  (info[kCGWindowLayer as String] as? Int) == 0,
                  let boundsInfo = info[kCGWindowBounds as String] as? [String: Any],
                  let bounds = CGRect(dictionaryRepresentation: boundsInfo as CFDictionary)
            else { return false }
            return screenSizes.contains {
                abs($0.width - bounds.width) < 1 && abs($0.height - bounds.height) < 1
            }
        }
    }
}
