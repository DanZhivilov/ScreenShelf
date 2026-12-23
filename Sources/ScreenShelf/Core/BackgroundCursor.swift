import CoreGraphics
import Foundation

// Undocumented WindowServer functions (also used by Hammerspoon and others).
@_silgen_name("_CGSDefaultConnection")
private func cgsDefaultConnection() -> UInt32

@_silgen_name("CGSSetConnectionProperty")
private func cgsSetConnectionProperty(_ cid: UInt32, _ target: UInt32,
                                      _ key: CFString, _ value: CFTypeRef) -> Int32

/// Allows changing the cursor while the app is inactive.
/// macOS forbids this for background apps by default, and the shelf
/// deliberately never takes focus.
enum BackgroundCursor {
    static func enable() {
        let cid = cgsDefaultConnection()
        let result = cgsSetConnectionProperty(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
        DebugLog.write("background cursor: \(result)")
    }
}
