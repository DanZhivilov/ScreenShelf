import AppKit
import Observation

/// Local builds made from source: does this build match the code, and how to build it again.
/// Released versions have no project, so nothing here works or is visible in them.
@MainActor
@Observable
final class Developer {
    static let shared = Developer()

    enum Build: Equatable {
        case unknown
        /// Made from the code as it is now.
        case fresh
        case outdated
        case building
        case failed(Phrase)

        /// Only changed code calls for a click.
        var isProminent: Bool { self == .outdated }

        var text: Phrase {
            switch self {
            case .unknown: Phrase("Не знаю, свежая ли сборка", "Can’t tell whether the build is up to date")
            case .fresh: Phrase("Сборка свежая", "The build matches the code")
            case .outdated: Phrase("В коде есть изменения: пересобрать", "The code has changed: rebuild")
            case .building: Phrase("Собираю… (около минуты)", "Building… (about a minute)")
            case let .failed(problem): problem
            }
        }
    }

    let project = (Bundle.main.object(forInfoDictionaryKey: "ScreenShelfProject") as? String).map { URL(fileURLWithPath: $0, isDirectory: true) }
    private let sources = Bundle.main.object(forInfoDictionaryKey: "ScreenShelfSources") as? String
    var build = Build.unknown
    @ObservationIgnored private var comparing = false

    var builtAt: String {
        (Bundle.main.object(forInfoDictionaryKey: "ScreenShelfBuilt") as? String)?.replacingOccurrences(of: "-", with: " ") ?? "—"
    }

    func start() {
        guard project != nil else { return }
        compare()
        ReleaseRun.shared.reportInstalled()
        // The code changes without telling us, so look when the menu opens.
        NotificationCenter.default.addObserver(forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Developer.shared.compare() }
        }
    }

    // MARK: Is it fresh

    func compare() {
        guard let project, !comparing, build != .building else { return }
        comparing = true
        Task {
            let now = await Self.output(of: "Support/source-hash.sh", in: project)
            comparing = false
            if build != .building { build = Self.compare(built: sources, now: now) }
        }
    }

    nonisolated static func compare(built: String?, now: String?) -> Build {
        // Builds from before this check have nothing to compare with, so one more build is needed.
        guard let now, now.count == 64 else { return .unknown }
        return built == now ? .fresh : .outdated
    }

    // MARK: Rebuild

    /// Builds the app next to this one. This one is replaced only after it has quit.
    func rebuild() {
        // Both would build in the same folder.
        guard build != .building, !ReleaseRun.shared.running else { return }
        build = .building
        Task {
            if let problem = await install() { build = .failed(problem) }
        }
    }

    /// nil: ScreenShelf is quitting, and the new build opens by itself. version: what must come out.
    func install(version: String? = nil) async -> Phrase? {
        guard let project else { return Phrase("Не знаю, где лежит проект", "The project folder is unknown") }
        let app = Bundle.main.bundleURL, staged = URL(fileURLWithPath: app.path + ".new")
        DebugLog.write("rebuild started")
        let status = await Self.run("build.sh", ["--staged", staged.path], in: project, log: "update.log")
        guard status == 0 else {
            DebugLog.write("rebuild failed: \(status)")
            try? FileManager.default.removeItem(at: staged)
            return Phrase("Сборка не удалась, работает прежняя", "The build failed, the previous one still works")
        }
        let work = FileManager.default.temporaryDirectory.appendingPathComponent("ScreenShelfUpdate-\(UUID().uuidString)")
        let ready = Updater.Prepared(staged: staged, currentApp: app, work: work)
        let info = NSDictionary(contentsOf: staged.appendingPathComponent("Contents/Info.plist"))
        if let version, info?["CFBundleShortVersionString"] as? String != version {
            Updater.discard(ready)
            return Phrase("Собралась не версия \(version), работает прежняя сборка", "The build isn’t \(version), the previous one still works")
        }
        guard await AppState.shared.settleEdits() else {
            Updater.discard(ready)
            return Phrase("Отменено: в редакторе есть несохранённые правки", "Cancelled: the editor has unsaved changes")
        }
        do {
            try Updater.startSwap(ready) { _ in
                Task { @MainActor in
                    let problem = Updater.UpdateError.notClosed.phrase
                    Developer.shared.build = .failed(problem)
                    ReleaseRun.shared.installCancelled(problem)
                }
            }
        } catch {
            return Phrase("Не получилось заменить сборку, работает прежняя", "Couldn’t replace the build, the previous one still works")
        }
        DebugLog.write("rebuild done, quitting")
        NSApplication.shared.terminate(nil)
        return nil
    }

    func openLog(_ name: String = "update.log") {
        guard let project else { return }
        NSWorkspace.shared.open(project.appendingPathComponent(name))
    }

    // MARK: Scripts

    /// Everything the script says goes to the log in the project. It keeps running even if ScreenShelf quits.
    nonisolated static func run(_ script: String, _ arguments: [String], in project: URL, log: String) async -> Int32 {
        let log = project.appendingPathComponent(log)
        FileManager.default.createFile(atPath: log.path, contents: nil)
        return await launch(script, arguments, in: project, output: try? FileHandle(forWritingTo: log))
    }

    /// What a short script prints. nil if it fails.
    nonisolated static func output(of script: String, _ arguments: [String] = [], in project: URL) async -> String? {
        let file = FileManager.default.temporaryDirectory.appendingPathComponent("ScreenShelf-output-\(UUID().uuidString)")
        FileManager.default.createFile(atPath: file.path, contents: nil)
        defer { try? FileManager.default.removeItem(at: file) }
        guard await launch(script, arguments, in: project, output: try? FileHandle(forWritingTo: file)) == 0 else { return nil }
        return (try? String(contentsOf: file, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated private static func launch(_ script: String, _ arguments: [String], in project: URL, output: FileHandle?) async -> Int32 {
        await withCheckedContinuation { continuation in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [project.appendingPathComponent(script).path] + arguments
            process.currentDirectoryURL = project
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:" + (environment["PATH"] ?? "")
            process.environment = environment
            process.standardInput = FileHandle.nullDevice
            if let output {
                process.standardOutput = output
                process.standardError = output
            }
            process.terminationHandler = { finished in
                // Keep a reference to the process while it runs.
                _ = process
                continuation.resume(returning: finished.terminationStatus)
            }
            do { try process.run() } catch { continuation.resume(returning: -1) }
        }
    }
}
