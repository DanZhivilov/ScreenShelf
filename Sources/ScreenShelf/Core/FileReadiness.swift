import Foundation

enum FileReadiness {
    /// Ждёт, пока размер файла перестанет меняться (видео — 1 с, скрин — 0,25 с).
    /// Проверка живёт только для конкретного файла и заканчивается вместе с ним.
    static func waitUntilStable(_ url: URL, isVideo: Bool) async -> Bool {
        let interval: Double = isVideo ? 1.0 : 0.25
        let needed: Double = isVideo ? 1.0 : 0.25
        let maxWait: Double = isVideo ? 600 : 30
        var lastSize: Int64 = -1
        var stableFor = 0.0
        var waited = 0.0

        while waited <= maxWait {
            guard let size = size(of: url) else { return false }
            if size > 0 && size == lastSize {
                stableFor += interval
                if stableFor >= needed { return true }
            } else {
                stableFor = 0
                lastSize = size
            }
            try? await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
            waited += interval
        }
        return false
    }

    static func size(of url: URL) -> Int64? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path) else { return nil }
        return (attrs[.size] as? NSNumber)?.int64Value
    }
}
