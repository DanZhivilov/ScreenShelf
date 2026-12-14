import Foundation

struct AvailableUpdate: Equatable, Sendable {
    let version: String
    let url: URL
}

/// Автообновление через GitHub Releases.
/// В интернет уходит только запрос «какая последняя версия» — никаких данных.
enum Updater {
    static let repo = "ZhivilovDaniil/ScreenShelf"

    enum UpdateError: Error {
        case download, noApp, unpack
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// "1.10" новее "1.9".
    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0
            let y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }

    private struct Release: Decodable {
        struct Asset: Decodable {
            let name: String
            let browser_download_url: URL
        }
        let tag_name: String
        let assets: [Asset]
    }

    /// nil — обновления нет (или нет интернета).
    static func checkLatest() async -> AvailableUpdate? {
        guard let api = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { return nil }
        var request = URLRequest(url: api)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let release = try? JSONDecoder().decode(Release.self, from: data) else { return nil }
        let version = release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        guard isNewer(version, than: currentVersion),
              let asset = release.assets.first(where: { $0.name == "ScreenShelf.zip" }) else { return nil }
        return AvailableUpdate(version: version, url: asset.browser_download_url)
    }

    /// Скачивает новую версию, подменяет приложение и перезапускает его.
    static func install(_ update: AvailableUpdate) async throws {
        let fm = FileManager.default
        let (downloaded, response) = try await URLSession.shared.download(from: update.url)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw UpdateError.download }

        let work = fm.temporaryDirectory.appendingPathComponent("ScreenShelfUpdate-\(UUID().uuidString)")
        try fm.createDirectory(at: work, withIntermediateDirectories: true)
        let zip = work.appendingPathComponent("ScreenShelf.zip")
        try fm.moveItem(at: downloaded, to: zip)

        guard run("/usr/bin/ditto", ["-x", "-k", zip.path, work.path]) == 0 else { throw UpdateError.unpack }
        guard let newApp = findApp(in: work) else { throw UpdateError.noApp }

        // Подмена после выхода: сначала копия рядом, потом замена — старое не пропадёт, если что-то пойдёт не так.
        let script = """
        sleep 1
        /usr/bin/ditto "$0" "$1.new" && rm -rf "$1" && mv "$1.new" "$1"
        /usr/bin/xattr -dr com.apple.quarantine "$1" 2>/dev/null
        open "$1"
        rm -rf "$2"
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, newApp.path, Bundle.main.bundlePath, work.path]
        try process.run()
    }

    private static func findApp(in dir: URL) -> URL? {
        guard let enumerator = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) else { return nil }
        for case let url as URL in enumerator where url.lastPathComponent == "ScreenShelf.app" {
            return url
        }
        return nil
    }

    @discardableResult
    private static func run(_ executable: String, _ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        do {
            try process.run()
        } catch {
            return -1
        }
        process.waitUntilExit()
        return process.terminationStatus
    }
}
