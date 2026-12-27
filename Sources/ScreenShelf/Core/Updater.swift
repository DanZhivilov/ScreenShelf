import Foundation
import Security

struct AvailableUpdate: Codable, Equatable, Sendable {
    let version: String
    let url: URL
    /// Release notes: the body of the GitHub release.
    let notes: String
}

/// Automatic updates through GitHub Releases.
/// The only request asks for the latest version. No user data is sent.
enum Updater {
    static let repo = "DanZhivilov/ScreenShelf"
    static let assetName = "ScreenShelf.zip"

    enum CheckError: String, Error {
        case network, badResponse
    }

    enum UpdateError: PhraseError {
        case translocated, notWritable, download, noSpace, unpack, noApp, wrongApp, badSignature, copy, notClosed, notInstalled

        var phrase: Phrase {
            switch self {
            case .translocated: return Phrase("Сначала перетащи ScreenShelf в «Программы», потом обнови.",
                                              "Move ScreenShelf to the Applications folder first, then update.")
            case .notWritable: return Phrase("Нет прав на папку с приложением. Перетащи ScreenShelf в «Программы».",
                                             "ScreenShelf can’t write to its folder. Move it to Applications.")
            case .download: return Phrase("Не удалось скачать обновление. Проверь интернет и попробуй ещё раз.",
                                          "Couldn’t download the update. Check your connection and try again.")
            case .noSpace: return Phrase("На диске не хватает места для обновления. Освободи немного и попробуй ещё раз.",
                                         "There isn’t enough disk space for the update. Free up some space and try again.")
            case .copy: return Phrase("Не удалось записать новую версию. Попробуй ещё раз.",
                                      "Couldn’t write the new version. Try again.")
            case .notClosed: return Phrase("ScreenShelf не закрылся, поэтому обновление отменено. Прежняя версия на месте.",
                                           "ScreenShelf didn’t quit, so the update was cancelled. The previous version is still here.")
            case .notInstalled: return Phrase("В прошлый раз обновление не установилось, работает прежняя версия. Попробуй ещё раз.",
                                              "The last update wasn’t installed, and this is the previous version. Try again.")
            case .unpack: return Phrase("Архив обновления повреждён. Попробуй ещё раз позже.",
                                        "The update archive is damaged. Try again later.")
            case .noApp: return Phrase("В архиве обновления нет приложения.",
                                       "The update archive doesn’t contain the app.")
            case .wrongApp: return Phrase("Скачалась не та версия. Попробуй ещё раз позже.",
                                          "The wrong version was downloaded. Try again later.")
            case .badSignature: return Phrase("Подпись обновления не прошла проверку — оно не установлено.",
                                              "The update’s signature couldn’t be verified, so it wasn’t installed.")
            }
        }
    }

    static var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    /// "1.10" is newer than "1.9".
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
        let body: String?
        let assets: [Asset]
    }

    // MARK: Check

    /// nil means this is the latest version. An error means GitHub couldn't be reached.
    static func checkLatest() async throws -> AvailableUpdate? {
        guard let api = URL(string: "https://api.github.com/repos/\(repo)/releases/latest") else { return nil }
        var request = URLRequest(url: api)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.timeoutInterval = 15

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw CheckError.network
        }
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw CheckError.badResponse }
        return try update(from: data, current: currentVersion)
    }

    static func update(from data: Data, current: String) throws -> AvailableUpdate? {
        guard let release = try? JSONDecoder().decode(Release.self, from: data) else { throw CheckError.badResponse }
        let version = release.tag_name.trimmingCharacters(in: CharacterSet(charactersIn: "vV"))
        guard isNewer(version, than: current) else { return nil }
        // There is a newer version, but nothing to install yet.
        guard let asset = release.assets.first(where: { $0.name == assetName }) else { throw CheckError.badResponse }
        return AvailableUpdate(version: version, url: asset.browser_download_url, notes: release.body ?? "")
    }

    static let checkInterval: TimeInterval = 24 * 60 * 60

    /// 0 means it's time. A date in the future means that the clock was set back, so it doesn't count.
    static func untilNextCheck(last: Date?, now: Date = Date()) -> TimeInterval {
        guard let last, last <= now else { return 0 }
        return max(0, checkInterval - now.timeIntervalSince(last))
    }

    // MARK: Install

    /// A new version that is downloaded and verified.
    struct Prepared: Sendable {
        /// A complete copy next to the current app. It only has to be renamed.
        let staged: URL
        let currentApp: URL
        let work: URL
    }

    /// Downloads the new version, verifies it and puts it next to the current one. Nothing is replaced yet.
    static func prepare(_ update: AvailableUpdate, currentApp: URL = Bundle.main.bundleURL) async throws -> Prepared {
        let fm = FileManager.default

        // Running straight from Downloads (macOS uses a hidden copy): there is nothing to replace.
        guard !currentApp.path.contains("/AppTranslocation/") else { throw UpdateError.translocated }
        guard fm.isWritableFile(atPath: currentApp.deletingLastPathComponent().path) else { throw UpdateError.notWritable }

        let downloaded: URL
        do {
            let (file, response) = try await URLSession.shared.download(from: update.url)
            guard (response as? HTTPURLResponse)?.statusCode == 200 else {
                try? fm.removeItem(at: file)
                throw UpdateError.download
            }
            downloaded = file
        } catch let error as UpdateError {
            throw error
        } catch {
            throw isNoSpace(error) ? UpdateError.noSpace : UpdateError.download
        }

        let work = fm.temporaryDirectory.appendingPathComponent("ScreenShelfUpdate-\(UUID().uuidString)")
        do {
            try fm.createDirectory(at: work, withIntermediateDirectories: true)
            let zip = work.appendingPathComponent(assetName)
            try fm.moveItem(at: downloaded, to: zip)

            try unpack(zip, to: work.appendingPathComponent("unpacked"))
            guard let newApp = findApp(in: work.appendingPathComponent("unpacked")) else { throw UpdateError.noApp }

            // Is this really ScreenShelf, and really newer?
            guard let info = Bundle(url: newApp)?.infoDictionary,
                  info["CFBundleIdentifier"] as? String == Bundle(url: currentApp)?.bundleIdentifier,
                  let newVersion = info["CFBundleShortVersionString"] as? String,
                  isNewer(newVersion, than: currentVersion) else { throw UpdateError.wrongApp }

            // Is it signed with the same certificate as the current version?
            guard signatureIsTrusted(newApp, like: currentApp) else { throw UpdateError.badSignature }

            return Prepared(staged: try stage(newApp, nextTo: currentApp), currentApp: currentApp, work: work)
        } catch {
            try? fm.removeItem(at: work)
            throw isNoSpace(error) ? UpdateError.noSpace : error
        }
    }

    /// The user changed their mind.
    static func discard(_ prepared: Prepared) {
        try? FileManager.default.removeItem(at: prepared.staged)
        try? FileManager.default.removeItem(at: prepared.work)
    }

    enum SwapResult: Int32 {
        case installed = 0
        /// The old version still runs, and nothing has changed.
        case notClosed = 3
        /// The old version is back in its place.
        case failed = 4
    }

    /// Hands the swap to a small script that waits for the app to quit, renames the two versions and opens
    /// the new one. The old version is removed only once the new one is in place, and comes back if anything goes wrong.
    /// If the app doesn't quit in time, the update is cancelled: files of a running app must not change.
    /// After a successful return the app must quit. If it still runs when the script ends, finished tells why.
    @discardableResult
    static func startSwap(_ prepared: Prepared, after pid: Int32 = ProcessInfo.processInfo.processIdentifier,
                          open: String = "/usr/bin/open", wait: TimeInterval = 20,
                          finished: (@Sendable (SwapResult) -> Void)? = nil) throws -> Process {
        let script = """
        new="$0"; dst="$1"; work="$2"; pid="$3"; open="$4"; tries="$5"
        i=0
        while /bin/kill -0 "$pid" 2>/dev/null; do
            if [ "$i" -ge "$tries" ]; then rm -rf "$new" "$work"; exit 3; fi
            sleep 0.1; i=$((i + 1))
        done
        # Nothing may stop the script between the two renames.
        trap '' HUP INT TERM
        result=0
        rm -rf "$dst.old"
        if [ -x "$new/Contents/MacOS/ScreenShelf" ] && [ ! -e "$dst.old" ] && mv "$dst" "$dst.old" && mv "$new" "$dst"; then
            rm -rf "$dst.old"
        else
            [ -d "$dst" ] || mv "$dst.old" "$dst"
            rm -rf "$new"
            result=4
        fi
        /usr/bin/xattr -dr com.apple.quarantine "$dst" 2>/dev/null
        "$open" "$dst"
        rm -rf "$work"
        exit "$result"
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c", script,
            prepared.staged.path, prepared.currentApp.path, prepared.work.path, String(pid), open, String(Int(wait * 10))
        ]
        if let finished {
            process.terminationHandler = { finished(SwapResult(rawValue: $0.terminationStatus) ?? .failed) }
        }
        do {
            try process.run()
        } catch {
            discard(prepared)
            throw error
        }
        return process
    }

    // MARK: Copying

    static func unpack(_ zip: URL, to folder: URL) throws {
        let result = run("/usr/bin/ditto", ["-x", "-k", zip.path, folder.path])
        // On a full disk ditto reports success, and only its messages tell what happened.
        if result.errors.contains("No space left on device") { throw UpdateError.noSpace }
        guard result.status == 0 else { throw UpdateError.unpack }
    }

    /// Puts a copy of the new version next to the current one and checks it there. The disk may fill up
    /// while copying, so this happens while the current version still works and can show an error.
    static func stage(_ newApp: URL, nextTo currentApp: URL) throws -> URL {
        let fm = FileManager.default
        let staged = URL(fileURLWithPath: currentApp.path + ".new")
        do {
            if fm.fileExists(atPath: staged.path) { try fm.removeItem(at: staged) }
            try fm.copyItem(at: newApp, to: staged)
            guard hasExecutable(staged), signatureIsTrusted(staged, like: currentApp) else { throw UpdateError.copy }
            return staged
        } catch {
            try? fm.removeItem(at: staged)
            throw isNoSpace(error) ? UpdateError.noSpace : UpdateError.copy
        }
    }

    private static func hasExecutable(_ app: URL) -> Bool {
        let contents = app.appendingPathComponent("Contents")
        guard let info = NSDictionary(contentsOf: contents.appendingPathComponent("Info.plist")),
              let name = info["CFBundleExecutable"] as? String else { return false }
        return FileManager.default.isExecutableFile(atPath: contents.appendingPathComponent("MacOS/\(name)").path)
    }

    static func isNoSpace(_ error: Error) -> Bool {
        let error = error as NSError
        switch (error.domain, error.code) {
        case (NSCocoaErrorDomain, NSFileWriteOutOfSpaceError), (NSPOSIXErrorDomain, Int(ENOSPC)): return true
        default: return (error.userInfo[NSUnderlyingErrorKey] as? Error).map(isNoSpace) ?? false
        }
    }

    // MARK: Signature

    /// The new version must be signed with the same certificate as the current one.
    /// If the current one has no certificate (ad-hoc, versions before permanent signing),
    /// only check that the signature is intact and the files aren't damaged.
    static func signatureIsTrusted(_ app: URL, like currentApp: URL = Bundle.main.bundleURL) -> Bool {
        var newCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &newCode) == errSecSuccess,
              let newCode else { return false }

        var requirement: SecRequirement?
        var current: SecStaticCode?
        if SecStaticCodeCreateWithPath(currentApp as CFURL, [], &current) == errSecSuccess,
           let current, hasCertificate(current) {
            guard SecCodeCopyDesignatedRequirement(current, [], &requirement) == errSecSuccess,
                  requirement != nil else { return false }
        }

        let flags = SecCSFlags(rawValue: UInt32(kSecCSCheckAllArchitectures) | UInt32(kSecCSStrictValidate))
        return SecStaticCodeCheckValidity(newCode, flags, requirement) == errSecSuccess
    }

    private static func hasCertificate(_ code: SecStaticCode) -> Bool {
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(code, SecCSFlags(rawValue: UInt32(kSecCSSigningInformation)), &info) == errSecSuccess,
              let info,
              let dict = (info as NSDictionary) as? [String: Any],
              let certificates = dict[kSecCodeInfoCertificates as String] as? [Any] else { return false }
        return !certificates.isEmpty
    }

    // MARK: Helpers

    private static func findApp(in dir: URL) -> URL? {
        guard let enumerator = FileManager.default.enumerator(at: dir, includingPropertiesForKeys: nil) else { return nil }
        for case let url as URL in enumerator where url.lastPathComponent == "ScreenShelf.app" {
            return url
        }
        return nil
    }

    private static func run(_ executable: String, _ arguments: [String]) -> (status: Int32, errors: String) {
        let process = Process(), errors = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = errors
        do {
            try process.run()
        } catch {
            return (-1, "")
        }
        let text = String(decoding: errors.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()
        return (process.terminationStatus, text)
    }
}
