import os

enum Log {
    private static let subsystem = "com.daniil.screenshelf"
    static let watcher = Logger(subsystem: subsystem, category: "watcher")
    static let ocr = Logger(subsystem: subsystem, category: "ocr")
    static let files = Logger(subsystem: subsystem, category: "files")
    static let ui = Logger(subsystem: subsystem, category: "ui")
}
