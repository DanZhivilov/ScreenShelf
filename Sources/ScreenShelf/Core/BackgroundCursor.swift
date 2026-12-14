import CoreGraphics
import Foundation

// Недокументированные функции WindowServer (используются Hammerspoon и др.).
@_silgen_name("_CGSDefaultConnection")
private func cgsDefaultConnection() -> UInt32

@_silgen_name("CGSSetConnectionProperty")
private func cgsSetConnectionProperty(_ cid: UInt32, _ target: UInt32,
                                      _ key: CFString, _ value: CFTypeRef) -> Int32

/// Разрешает менять курсор, когда приложение не активно.
/// macOS по умолчанию запрещает это фоновым приложениям, а полочка
/// специально не забирает фокус.
enum BackgroundCursor {
    static func enable() {
        let cid = cgsDefaultConnection()
        let result = cgsSetConnectionProperty(cid, cid, "SetsCursorInBackground" as CFString, kCFBooleanTrue)
        DebugLog.write("background cursor: \(result)")
    }
}
