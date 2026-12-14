import Foundation

/// Подробный журнал в файл debug.log рядом с проектом (для отладки).
enum DebugLog {
    private static let queue = DispatchQueue(label: "debuglog")
    private static let formatter = ISO8601DateFormatter()

    static let url: URL = {
        if let project = Bundle.main.object(forInfoDictionaryKey: "ScreenShelfProject") as? String {
            return URL(fileURLWithPath: project).appendingPathComponent("debug.log")
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ScreenShelf", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        return support.appendingPathComponent("debug.log")
    }()

    static func write(_ message: String) {
        let line = "\(formatter.string(from: Date())) \(message)\n"
        queue.async {
            guard let data = line.data(using: .utf8) else { return }
            if let handle = try? FileHandle(forWritingTo: url) {
                handle.seekToEndOfFile()
                handle.write(data)
                try? handle.close()
            } else {
                try? data.write(to: url)
            }
        }
    }
}
