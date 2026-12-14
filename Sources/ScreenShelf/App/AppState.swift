import AppKit
import Observation
import ServiceManagement
import SwiftUI

@MainActor
@Observable
final class AppState {
    static let shared = AppState()

    private enum Keys {
        static let autoHide = "autoHideSeconds"
        static let pause = "pausePopup"
        static let hotKey = "hotKeyPreset"
    }

    var autoHideSeconds: Double {
        didSet { UserDefaults.standard.set(autoHideSeconds, forKey: Keys.autoHide) }
    }
    var pausePopup: Bool {
        didSet { UserDefaults.standard.set(pausePopup, forKey: Keys.pause) }
    }
    var hotKeyPreset: HotKeyPreset {
        didSet {
            UserDefaults.standard.set(hotKeyPreset.rawValue, forKey: Keys.hotKey)
            registerHotKey()
        }
    }

    /// Папка, куда macOS сохраняет скриншоты (меняется в ⌘⇧5 → Параметры).
    var watchedFolder: URL = ScreencaptureSettings.currentFolder()
    var history: [HistoryItem] = []
    /// Скрины, которые ещё обрабатываются (показываются на полочке сразу).
    var pending: [HistoryItem] = []

    static let shelfLimit = 20
    var shelfItems: [HistoryItem] { Array((pending + history).prefix(Self.shelfLimit)) }

    func isPending(_ item: HistoryItem) -> Bool {
        pending.contains { $0.id == item.id }
    }
    var problem: String?
    var hotKeyError: String?
    var updating = false
    var updateError: String?
    var publishing = false
    var publishResult: String?
    var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled
    var loginError: String?

    let shelf = ShelfController()

    @ObservationIgnored private var watcher: InboxWatcher?
    @ObservationIgnored private var queue: ProcessingQueue?
    @ObservationIgnored private var hotKey: HotKey?
    @ObservationIgnored private let store = HistoryStore()

    private init() {
        let d = UserDefaults.standard
        let hide = d.double(forKey: Keys.autoHide)
        autoHideSeconds = hide > 0 ? hide : 15
        pausePopup = d.bool(forKey: Keys.pause)
        hotKeyPreset = d.string(forKey: Keys.hotKey).flatMap(HotKeyPreset.init(rawValue:)) ?? .optionShiftS
        history = store.load()
    }

    func start() {
        DebugLog.write("=== START, bundle: \(Bundle.main.bundleURL.path)")
        FrontAppTracker.shared.start()
        OCRService.warmUp()
        registerHotKey()
        startWatching()
    }

    /// Перечитывает папку скриншотов macOS и начинает следить за ней.
    func startWatching() {
        watchedFolder = ScreencaptureSettings.currentFolder()
        DebugLog.write("watch folder: \(watchedFolder.path)")

        if queue == nil {
            queue = ProcessingQueue { [weak self] job in
                await self?.handle(job)
            }
        }

        watcher?.stop()
        let newWatcher = InboxWatcher(
            url: watchedFolder,
            onNewFiles: { [weak self] urls in self?.enqueue(urls) },
            onMissing: { [weak self] in
                self?.problem = "Папка скриншотов пропала"
            }
        )
        watcher = newWatcher
        let started = newWatcher.start()
        DebugLog.write("watcher started: \(started)")
        if started {
            problem = nil
            Log.watcher.info("Watching \(self.watchedFolder.path, privacy: .public)")
        } else {
            problem = "Нет доступа к папке скриншотов"
        }
    }

    private func enqueue(_ urls: [URL]) {
        let app = FrontAppTracker.shared.current
        DebugLog.write("enqueue \(urls.map(\.lastPathComponent)), app: \(app?.short ?? "nil")")
        for url in urls {
            let ext = url.pathExtension.lowercased()
            let placeholder = HistoryItem(
                originalName: url.lastPathComponent,
                currentURL: url,
                category: .other,
                app: app?.short,
                date: Date(),
                isVideo: ext == "mov" || ext == "mp4",
                duration: nil
            )
            pending.insert(placeholder, at: 0)
            queue?.enqueue(Job(url: url, app: app, placeholderID: placeholder.id))
        }
        // Полочка всплывает сразу, не дожидаясь обработки.
        if !pausePopup {
            shelf.show()
        }
        shelf.relayoutSoon()
    }

    private func handle(_ job: Job) async {
        let result = await Processor.process(job)
        pending.removeAll { $0.id == job.placeholderID }
        guard let item = result else {
            shelf.relayoutSoon()
            DebugLog.write("processor returned nil (file gone)")
            return
        }
        DebugLog.write("done: \(item.displayName), failed: \(item.failed) \(item.errorText ?? "")")
        history.insert(item, at: 0)
        if history.count > HistoryStore.limit {
            history.removeLast(history.count - HistoryStore.limit)
        }
        store.save(history)
        if !pausePopup {
            shelf.show()
            DebugLog.write("shelf shown")
        }
        shelf.relayoutSoon()
    }

    // MARK: Действия

    /// Готовые (не в обработке и без ошибки) скрины на полочке.
    var readyShelfItems: [HistoryItem] {
        shelfItems.filter { !$0.failed && !isPending($0) }
    }

    var selectedItems: [HistoryItem] {
        readyShelfItems.filter { shelf.selection.contains($0.id) }
    }

    /// Что тащить при перетаскивании карточки: все выделенные, если она среди них.
    func dragURLs(for item: HistoryItem) -> [URL] {
        if shelf.selection.contains(item.id) {
            return selectedItems.map(\.currentURL)
        }
        return [item.currentURL]
    }

    func selectAll() {
        shelf.selection = Set(readyShelfItems.map(\.id))
    }

    func open(_ item: HistoryItem) {
        NSWorkspace.shared.open(item.currentURL)
    }

    func copyFiles(_ items: [HistoryItem]) {
        guard !items.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.writeObjects(items.map { $0.currentURL as NSURL })
    }

    func share(_ items: [HistoryItem]) {
        guard !items.isEmpty, let anchor = shelf.anchorView else { return }
        let picker = NSSharingServicePicker(items: items.map(\.currentURL))
        picker.show(relativeTo: NSRect(x: 20, y: 20, width: 1, height: 1), of: anchor, preferredEdge: .maxY)
    }

    func openRoot() {
        NSWorkspace.shared.open(watchedFolder)
    }

    func reveal(_ item: HistoryItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.currentURL])
    }

    func copy(_ item: HistoryItem) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        if !item.isVideo, let image = NSImage(contentsOf: item.currentURL) {
            pasteboard.writeObjects([image])
        } else {
            pasteboard.writeObjects([item.currentURL as NSURL])
        }
    }

    func rename(_ item: HistoryItem, to raw: String) {
        let base = Namer.cleanManual(raw)
        guard !base.isEmpty, base != item.baseName else { return }
        perform(item) { try FileOrganizer.rename(item.currentURL, toBase: base) }
    }

    func restoreOriginalName(_ item: HistoryItem) {
        guard item.originalBase != item.baseName else { return }
        perform(item) { try FileOrganizer.rename(item.currentURL, toBase: item.originalBase) }
    }

    func trash(_ item: HistoryItem) {
        do {
            try FileManager.default.trashItem(at: item.currentURL, resultingItemURL: nil)
            history.removeAll { $0.id == item.id }
            shelf.selection.remove(item.id)
            store.save(history)
            shelf.relayoutSoon()
        } catch {
            Log.files.error("Trash failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func perform(_ item: HistoryItem, _ operation: () throws -> URL) {
        do {
            let url = try operation()
            if let index = history.firstIndex(where: { $0.id == item.id }) {
                history[index].currentURL = url
                store.save(history)
            }
        } catch {
            Log.files.error("File operation failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    // MARK: Обновление

    var buildTime: String {
        (Bundle.main.object(forInfoDictionaryKey: "ScreenShelfBuilt") as? String)?
            .replacingOccurrences(of: "-", with: " ") ?? "—"
    }

    private var projectURL: URL? {
        (Bundle.main.object(forInfoDictionaryKey: "ScreenShelfProject") as? String)
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// Пересобирает приложение из исходников и перезапускается.
    func updateApp() {
        guard !updating else { return }
        guard let project = projectURL else {
            updateError = "Не знаю, где лежит проект"
            return
        }
        updating = true
        updateError = nil
        DebugLog.write("update started")
        Task {
            let status = await Self.runScript("build.sh", arguments: [], project: project, log: "update.log")
            if status == 0 {
                DebugLog.write("update built, relaunching")
                Self.relaunch()
                NSApplication.shared.terminate(nil)
            } else {
                DebugLog.write("update failed: \(status)")
                updating = false
                updateError = "Сборка не удалась"
            }
        }
    }

    func openUpdateLog() {
        guard let project = projectURL else { return }
        NSWorkspace.shared.open(project.appendingPathComponent("update.log"))
    }

    /// Коммит и пуш на GitHub через publish.sh.
    func publishToGitHub() {
        guard !publishing else { return }
        guard let project = projectURL else {
            publishResult = "Не знаю, где лежит проект"
            return
        }
        publishing = true
        publishResult = nil
        let formatter = DateFormatter()
        formatter.dateFormat = "dd.MM HH:mm"
        let message = "Обновление \(formatter.string(from: Date()))"
        Task {
            let status = await Self.runScript("publish.sh", arguments: [message], project: project, log: "publish.log")
            publishing = false
            publishResult = status == 0 ? "Отправлено на GitHub ✓" : "Не удалось отправить"
            DebugLog.write("publish finished: \(status)")
        }
    }

    func openPublishLog() {
        guard let project = projectURL else { return }
        NSWorkspace.shared.open(project.appendingPathComponent("publish.log"))
    }

    nonisolated private static func runScript(_ script: String, arguments: [String],
                                              project: URL, log logName: String) async -> Int32 {
        await withCheckedContinuation { continuation in
            let log = project.appendingPathComponent(logName)
            FileManager.default.createFile(atPath: log.path, contents: nil)
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/bin/bash")
            process.arguments = [project.appendingPathComponent(script).path] + arguments
            process.currentDirectoryURL = project
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:" + (environment["PATH"] ?? "")
            process.environment = environment
            if let handle = try? FileHandle(forWritingTo: log) {
                process.standardOutput = handle
                process.standardError = handle
            }
            process.terminationHandler = { finished in
                // Держим ссылку на процесс, пока он работает.
                _ = process
                continuation.resume(returning: finished.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                continuation.resume(returning: -1)
            }
        }
    }

    private static func relaunch() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", "sleep 1; open \"$0\"", Bundle.main.bundlePath]
        try? process.run()
    }

    // MARK: Настройки

    func showSettings() {
        WindowManager.shared.show(id: "settings", title: "Настройки ScreenShelf", size: CGSize(width: 480, height: 360)) {
            SettingsView().environment(self)
        }
    }

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            loginError = nil
        } catch {
            loginError = "Не получилось: \(error.localizedDescription)"
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func registerHotKey() {
        hotKey = nil
        hotKey = HotKey(keyCode: hotKeyPreset.keyCode, modifiers: hotKeyPreset.modifiers) { [weak self] in
            self?.shelf.toggle()
        }
        hotKeyError = hotKey == nil ? "Это сочетание уже занято другим приложением" : nil
    }
}
