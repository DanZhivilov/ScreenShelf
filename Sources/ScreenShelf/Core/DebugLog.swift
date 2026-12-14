import Foundation

/// Подробный журнал для отладки. Пишется только в сборке разработчика
/// (с исходниками), у друзей выключен. Размер ограничен ~1 МБ.
enum DebugLog {
    private static let queue = DispatchQueue(label: "debuglog")
    private static let formatter = ISO8601DateFormatter()
    private static let maxSize = 1_000_000
    private static let keepSize = 200_000

    static let enabled = Bundle.main.object(forInfoDictionaryKey: "ScreenShelfProject") != nil

    static let url: URL = {
        if let project = Bundle.main.object(forInfoDictionaryKey: "ScreenShelfProject") as? String {
            return URL(fileURLWithPath: project).appendingPathComponent("debug.log")
        }
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ScreenShelf", isDirectory: true)
        return support.appendingPathComponent("debug.log")
    }()

    /// Обрезает журнал, если он разросся: оставляет последние записи.
    static func trimIfNeeded() {
        guard enabled else { return }
        queue.async {
            guard let data = try? Data(contentsOf: url), data.count > maxSize else { return }
            try? data.suffix(keepSize).write(to: url, options: .atomic)
        }
    }

    static func write(_ message: String) {
        guard enabled else { return }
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
