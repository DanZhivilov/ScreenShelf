import Foundation
import os

enum Log {
    private static let subsystem = "com.daniil.screenshelf"
    static let watcher = Logger(subsystem: subsystem, category: "watcher")
    static let ocr = Logger(subsystem: subsystem, category: "ocr")
    static let files = Logger(subsystem: subsystem, category: "files")
    static let ui = Logger(subsystem: subsystem, category: "ui")

    /// Everyone who can read the logs of this Mac sees them, and names of screenshots say what is on them.
    /// The text of an error has such a name, its code doesn't.
    static func code(_ error: Error) -> String {
        let error = error as NSError
        let code = "\(error.domain) \(error.code)"
        return (error.userInfo[NSUnderlyingErrorKey] as? NSError).map { "\(code), \(Self.code($0))" } ?? code
    }
}
