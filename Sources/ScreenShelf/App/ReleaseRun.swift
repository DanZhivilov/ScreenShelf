import AppKit
import Observation

/// Releasing a new version from a local build, one step after another. The work is done by release.sh, which stays
/// on the Mac of the maintainer: without it there is no such button.
@MainActor
@Observable
final class ReleaseRun {
    static let shared = ReleaseRun()

    enum Step: String, CaseIterable {
        case check, tests, version, build, push, upload, publish, verify
        /// Done by the app itself: it can't replace itself from a script it waits for.
        case install

        var title: Phrase {
            switch self {
            case .check: Phrase("Нет незакоммиченных изменений", "No uncommitted changes")
            case .tests: Phrase("Тесты", "Tests")
            case .version: Phrase("Номер версии", "Version number")
            case .build: Phrase("Сборка и подпись", "Build and signature")
            case .push: Phrase("Код на GitHub", "Code on GitHub")
            case .upload: Phrase("Черновик релиза: загрузка и проверка", "Draft release: upload and check")
            case .publish: Phrase("Релиз виден всем", "Release is public")
            case .verify: Phrase("Релиз скачивается, версия и подпись верны", "Release downloads, version and signature are right")
            case .install: Phrase("Моя сборка обновлена", "My build is updated")
            }
        }
    }

    enum Mark: Equatable { case waiting, running, done, failed }

    /// What will be released. Comes from release.sh --plan.
    struct Plan: Equatable {
        var current = "", resume = "", minor = "", patch = ""
        var newFiles: [String] = [], dirty: [String] = []

        init?(_ text: String) {
            for line in text.split(separator: "\n") {
                guard let sign = line.firstIndex(of: "=") else { continue }
                let value = String(line[line.index(after: sign)...])
                switch line[..<sign] {
                case "current": current = value
                case "resume": resume = value
                case "minor": minor = value
                case "patch": patch = value
                case "new": newFiles.append(value)
                case "dirty": dirty.append(value)
                default: continue
                }
            }
            guard !current.isEmpty, !minor.isEmpty, !patch.isEmpty else { return nil }
        }

        /// An unfinished release keeps its number.
        var versions: [String] { resume.isEmpty ? [minor, patch] : [resume] }
    }

    var plan: Plan?
    var version = ""
    var english = ""
    var russian = ""
    private(set) var marks: [Step: Mark] = [:]
    private(set) var problem: Phrase?
    private(set) var running = false
    private(set) var loading = false
    private(set) var isTrial = false
    /// Set when everything is done.
    private(set) var released: String?

    @ObservationIgnored private var watcher: DispatchSourceFileSystemObject?
    private static let log = "release.log"
    private static let script = "release.sh"

    private var project: URL? { Developer.shared.project }
    private var folder: URL? { project?.appendingPathComponent("build/release", isDirectory: true) }
    private var notesFile: URL? { folder?.appendingPathComponent("notes.md") }
    /// The version this build is about to be replaced with.
    private var marker: URL? { folder?.appendingPathComponent("installing") }

    var isAvailable: Bool {
        project.map { FileManager.default.fileExists(atPath: $0.appendingPathComponent(Self.script).path) } ?? false
    }

    var canStart: Bool {
        !running && !loading && Developer.shared.build != .building && plan?.dirty.isEmpty == true && !version.isEmpty
            && !english.trimmed.isEmpty && !russian.trimmed.isEmpty
    }

    // MARK: Window

    func show() {
        guard isAvailable else { return }
        if !running, let notes = notesFile.flatMap({ try? String(contentsOf: $0, encoding: .utf8) }) {
            (english, russian) = Self.split(notes)
        }
        present()
        refresh()
    }

    private func present() {
        WindowManager.shared.show(id: "release", title: Phrase("Выпуск обновления", "Release an Update"),
                                  size: CGSize(width: 520, height: 640), onClose: { ReleaseRun.shared.saveNotes() }) {
            ReleaseView()
        }
    }

    func refresh() {
        guard let project, !running, !loading else { return }
        loading = true
        Task {
            let answer = await Developer.output(of: Self.script, ["--plan"], in: project)
            loading = false
            plan = answer.flatMap(Plan.init)
            if let plan, !plan.versions.contains(version) { version = plan.versions[0] }
            if plan == nil, problem == nil { problem = Phrase("GitHub не отвечает", "GitHub doesn’t answer") }
            if plan != nil, marks.isEmpty { problem = nil }
        }
    }

    // MARK: Run

    /// trial: on a temporary copy with a fake GitHub. Nothing leaves this Mac, and this build stays.
    func start(trial: Bool) {
        guard canStart, let project, let notesFile, let folder else { return }
        guard saveNotes() else {
            problem = Phrase("Не удалось сохранить «Что нового»", "Couldn’t save the release notes")
            return
        }
        running = true
        isTrial = trial
        problem = nil
        released = nil
        marks = [:]
        let version = version
        let arguments = (trial ? ["--dry-run"] : []) + ["--version", version, "--notes", notesFile.path]
        Task {
            let log = project.appendingPathComponent(Self.log)
            FileManager.default.createFile(atPath: log.path, contents: nil)
            watch(log)
            let status = await Developer.run(Self.script, arguments, in: project, log: Self.log)
            watcher?.cancel()
            watcher = nil
            read(log)
            guard status == 0 else { return stop(at: failedStep, problem) }
            if trial {
                running = false
                released = version
                return
            }
            marks[.install] = .running
            try? Data(version.utf8).write(to: folder.appendingPathComponent("installing"), options: .atomic)
            // Without an error this build is gone, and the new one shows the result.
            if let problem = await Developer.shared.install(version: version) {
                if let marker { try? FileManager.default.removeItem(at: marker) }
                stop(at: .install, problem)
            }
        }
    }

    private var failedStep: Step { Step.allCases.first { marks[$0] == .running || marks[$0] == .failed } ?? .check }

    private func stop(at step: Step, _ problem: Phrase?) {
        running = false
        marks[step] = .failed
        self.problem = problem ?? Phrase("Шаг не удался, подробности в логе", "The step failed, see the log")
        refresh()
    }

    /// At launch: this is the build that the release has installed, or the old one if it couldn't be replaced.
    func reportInstalled() {
        guard let marker, let text = try? String(contentsOf: marker, encoding: .utf8) else { return }
        try? FileManager.default.removeItem(at: marker)
        for step in Step.allCases { marks[step] = .done }
        version = text.trimmed
        if AppState.shared.currentVersion == version {
            released = version
            // The next release has its own.
            if let notesFile { try? FileManager.default.removeItem(at: notesFile) }
        } else {
            marks[.install] = .failed
            problem = Phrase("Моя сборка не заменилась, работает прежняя", "My build wasn’t replaced, the previous one still works")
        }
        present()
        refresh()
    }

    /// ScreenShelf didn't quit, so its build stays.
    func installCancelled(_ problem: Phrase) {
        guard running, let marker else { return }
        try? FileManager.default.removeItem(at: marker)
        stop(at: .install, problem)
    }

    // MARK: Log

    /// The system tells when the log grows, nothing is polled.
    private func watch(_ log: URL) {
        let file = open(log.path, O_EVTONLY)
        guard file >= 0 else { return }
        let source = DispatchSource.makeFileSystemObjectSource(fileDescriptor: file, eventMask: [.write, .extend], queue: .main)
        source.setEventHandler { MainActor.assumeIsolated { ReleaseRun.shared.read(log) } }
        source.setCancelHandler { close(file) }
        source.resume()
        watcher = source
    }

    private func read(_ log: URL) {
        guard let data = try? Data(contentsOf: log) else { return }
        (marks, problem) = Self.parse(String(decoding: data, as: UTF8.self))
    }

    func openLog() { Developer.shared.openLog(Self.log) }

    /// "@tests start", "@tests done", "@tests already" and "✗ по-русски | in English".
    nonisolated static func parse(_ log: String) -> (marks: [Step: Mark], problem: Phrase?) {
        var marks: [Step: Mark] = [:], problem: Phrase?
        for line in log.split(whereSeparator: \.isNewline) {
            if line.hasPrefix("@") {
                let words = line.dropFirst().split(separator: " ")
                guard words.count == 2, let step = Step(rawValue: String(words[0])) else { continue }
                marks[step] = words[1] == "start" ? .running : .done
            } else if line.hasPrefix("✗ "), let bar = line.range(of: " | ") {
                problem = Phrase(String(line[line.index(line.startIndex, offsetBy: 2)..<bar.lowerBound]), String(line[bar.upperBound...]))
            }
        }
        if problem != nil, let step = Step.allCases.first(where: { marks[$0] == .running }) { marks[step] = .failed }
        return (marks, problem)
    }

    // MARK: Release notes

    @discardableResult
    func saveNotes() -> Bool {
        guard let notesFile, let folder else { return false }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return (try? Data(Self.join(english: english, russian: russian).utf8).write(to: notesFile, options: .atomic)) != nil
    }

    /// English first, then an empty line and Russian.
    nonisolated static func join(english: String, russian: String) -> String { "\(english.trimmed)\n\n\(russian.trimmed)\n" }

    nonisolated static func split(_ notes: String) -> (english: String, russian: String) {
        let blocks = notes.trimmed.components(separatedBy: "\n\n")
        let start = blocks.firstIndex { $0.prefix { $0 != "\n" }.contains { ("а"..."я").contains($0.lowercased()) || $0 == "ё" } } ?? blocks.count
        return (blocks[..<start].joined(separator: "\n\n").trimmed, blocks[start...].joined(separator: "\n\n").trimmed)
    }
}

private extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
