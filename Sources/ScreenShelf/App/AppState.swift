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
        static let shelfWidth = "shelfWidth"
        static let shelfListHeight = "shelfListHeight"
        static let shelfTint = "shelfTint"
        static let shelfTransparency = "shelfTransparency"
        static let customTint = "customTint"
        static let language = "language"
    }

    // MARK: Язык

    /// Язык интерфейса. Меняется сразу: SwiftUI перерисует всё сам, заголовки окон обновит WindowManager.
    var language: AppLanguage {
        didSet {
            guard language != oldValue else { return }
            UserDefaults.standard.set(language.rawValue, forKey: Keys.language)
            AppLanguage.updateMirror(language)
            WindowManager.shared.languageChanged()
        }
    }

    /// Свой цвет из палитры.
    var customTint: Color {
        didSet {
            if let rgb = NSColor(customTint).usingColorSpace(.sRGB) {
                UserDefaults.standard.set(
                    [Double(rgb.redComponent), Double(rgb.greenComponent), Double(rgb.blueComponent)],
                    forKey: Keys.customTint
                )
            }
            shelf.applyTint()
            if shelfTint != .custom {
                shelfTint = .custom
            } else {
                previewShelf()
            }
        }
    }

    /// Итоговый цвет полочки (nil — без цвета).
    var shelfTintColor: Color? {
        shelfTint == .custom ? customTint : shelfTint.color
    }

    // MARK: Вид полочки

    var shelfTint: ShelfTint {
        didSet {
            UserDefaults.standard.set(shelfTint.rawValue, forKey: Keys.shelfTint)
            shelf.applyTint()
            previewShelf()
        }
    }
    /// 1 — чистое стекло, 0 — непрозрачно.
    var shelfTransparency: Double {
        didSet {
            UserDefaults.standard.set(shelfTransparency, forKey: Keys.shelfTransparency)
            previewShelf()
        }
    }

    /// Пока открыты настройки — показываем полочку, чтобы было видно изменения.
    func previewShelf() {
        guard shelf.holdOpen else { return }
        if !shelf.isVisible {
            shelf.show()
        }
    }

    // MARK: Размер полочки

    static let shelfWidthRange: ClosedRange<Double> = 280...440
    static let defaultShelfWidth: Double = 340
    /// Высота списка: от 2 до 8 карточек.
    static var shelfListHeightRange: ClosedRange<Double> {
        ShelfView.listHeight(forCards: 2)...ShelfView.listHeight(forCards: 8)
    }
    static var defaultShelfListHeight: Double { ShelfView.listHeight(forCards: 5) }

    var shelfWidth: Double {
        didSet { UserDefaults.standard.set(shelfWidth, forKey: Keys.shelfWidth) }
    }
    var shelfListHeight: Double {
        didSet { UserDefaults.standard.set(shelfListHeight, forKey: Keys.shelfListHeight) }
    }

    func resizeShelf(width: Double, listHeight: Double) {
        shelfWidth = min(max(width, Self.shelfWidthRange.lowerBound), Self.shelfWidthRange.upperBound)
        shelfListHeight = min(max(listHeight, Self.shelfListHeightRange.lowerBound), Self.shelfListHeightRange.upperBound)
        shelf.relayoutNow()
    }

    func resetShelfSize() {
        resizeShelf(width: Self.defaultShelfWidth, listHeight: Self.defaultShelfListHeight)
    }

    var autoHideSeconds: Double {
        didSet {
            UserDefaults.standard.set(autoHideSeconds, forKey: Keys.autoHide)
            previewShelf()
        }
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
    /// Пришли скрины, которые ты ещё не смотрел (точка на значке).
    var hasNewScreens = false
    var showNewDot: Bool = UserDefaults.standard.object(forKey: "showNewDot") as? Bool ?? true {
        didSet { UserDefaults.standard.set(showNewDot, forKey: "showNewDot") }
    }
    var showCategoryBadge: Bool = UserDefaults.standard.bool(forKey: "showCategoryBadge") {
        didSet {
            UserDefaults.standard.set(showCategoryBadge, forKey: "showCategoryBadge")
            previewShelf()
        }
    }
    /// Сколько скринов ScreenShelf уже назвал и разложил (для статистики).
    var namedCount: Int = UserDefaults.standard.integer(forKey: "namedCount") {
        didSet { UserDefaults.standard.set(namedCount, forKey: "namedCount") }
    }
    /// Через сколько дней убирать незакреплённые скрины в архив (0 — никогда).
    var archiveAfterDays: Int = UserDefaults.standard.integer(forKey: "archiveAfterDays") {
        didSet {
            UserDefaults.standard.set(archiveAfterDays, forKey: "archiveAfterDays")
            startArchiveChecks()
        }
    }
    /// Глобальный ⌥⇧C — скопировать последний скрин, не открывая полочку.
    var copyLastHotKeyOn: Bool = UserDefaults.standard.bool(forKey: "copyLastHotKey") {
        didSet {
            UserDefaults.standard.set(copyLastHotKeyOn, forKey: "copyLastHotKey")
            registerCopyHotKey()
        }
    }
    var copyHotKeyError: Phrase?
    /// Не всплывать поверх приложений, открытых на весь экран (видео, презентации).
    var quietInFullScreen: Bool = UserDefaults.standard.bool(forKey: "quietInFullScreen") {
        didSet { UserDefaults.standard.set(quietInFullScreen, forKey: "quietInFullScreen") }
    }
    /// Последний скрин сделан в полноэкранном приложении — полочку не показываем.
    @ObservationIgnored private var quietNow = false
    /// Встряхнуть мышку при перетаскивании — показать полочку.
    var shakeToShow: Bool = UserDefaults.standard.bool(forKey: "shakeToShow") {
        didSet {
            UserDefaults.standard.set(shakeToShow, forKey: "shakeToShow")
            ShakeDetector.shared.setEnabled(shakeToShow)
        }
    }
    /// Сразу класть новый скрин в буфер обмена.
    var autoCopyNew: Bool = UserDefaults.standard.bool(forKey: "autoCopyNew") {
        didSet { UserDefaults.standard.set(autoCopyNew, forKey: "autoCopyNew") }
    }
    /// Не показывать полочку на скриншотах и записи экрана.
    var hideFromCapture: Bool = UserDefaults.standard.bool(forKey: "hideFromCapture") {
        didSet {
            UserDefaults.standard.set(hideFromCapture, forKey: "hideFromCapture")
            shelf.applySharing()
        }
    }
    /// Последний выбранный фон для «красивого скрина».
    var beautyStyle: BeautyStyle = BeautyStyle(
        rawValue: UserDefaults.standard.string(forKey: "beautyStyle") ?? ""
    ) ?? .sunset {
        didSet { UserDefaults.standard.set(beautyStyle.rawValue, forKey: "beautyStyle") }
    }
    /// Скрины, которые ещё обрабатываются (показываются на полочке сразу).
    var pending: [HistoryItem] = []

    static let shelfLimit = 20
    /// Сверху — то, что ещё обрабатывается, потом закреплённые, потом остальные по времени.
    var shelfItems: [HistoryItem] {
        let pinnedItems = history.filter(\.isPinned)
        let others = history.filter { !$0.isPinned }
        return Array((pending + pinnedItems + others).prefix(Self.shelfLimit))
    }

    func isPending(_ item: HistoryItem) -> Bool {
        pending.contains { $0.id == item.id }
    }
    var problem: Phrase?
    var hotKeyError: Phrase?
    var updating = false
    var updateError: String?
    var publishing = false
    var publishResult: String?
    var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled
    var loginError: Phrase?

    let shelf = ShelfController()

    @ObservationIgnored private var watcher: InboxWatcher?
    @ObservationIgnored private var queue: ProcessingQueue?
    @ObservationIgnored private var hotKey: HotKey?
    @ObservationIgnored private var copyHotKey: HotKey?
    @ObservationIgnored private let store = HistoryStore()

    private init() {
        let d = UserDefaults.standard
        // Приветствие уже видели, а язык не выбран — значит, это обновление со старой русской версии.
        let startLanguage = AppLanguage.initial(
            saved: d.string(forKey: Keys.language),
            isUpgrade: d.bool(forKey: Self.welcomeKey),
            systemLanguage: Locale.preferredLanguages.first
        )
        // Запоминаем сразу: иначе после приветствия новый пользователь выглядел бы как обновившийся.
        d.set(startLanguage.rawValue, forKey: Keys.language)
        AppLanguage.updateMirror(startLanguage)
        language = startLanguage
        let hide = d.double(forKey: Keys.autoHide)
        autoHideSeconds = hide > 0 ? hide : 15
        pausePopup = d.bool(forKey: Keys.pause)
        hotKeyPreset = d.string(forKey: Keys.hotKey).flatMap(HotKeyPreset.init(rawValue:)) ?? .optionShiftS
        let savedWidth = d.double(forKey: Keys.shelfWidth)
        shelfWidth = savedWidth > 0 ? savedWidth : Self.defaultShelfWidth
        let savedHeight = d.double(forKey: Keys.shelfListHeight)
        shelfListHeight = savedHeight > 0 ? savedHeight : Self.defaultShelfListHeight
        shelfTint = d.string(forKey: Keys.shelfTint).flatMap(ShelfTint.init(rawValue:)) ?? .none
        if let rgb = d.array(forKey: Keys.customTint) as? [Double], rgb.count == 3 {
            customTint = Color(red: rgb[0], green: rgb[1], blue: rgb[2])
        } else {
            customTint = .teal
        }
        shelfTransparency = d.object(forKey: Keys.shelfTransparency) as? Double ?? 1
        history = store.load()
        pruneMissing()
    }

    /// Убирает из истории скрины, файлов которых больше нет на диске.
    func pruneMissing() {
        let fm = FileManager.default
        let before = history.count
        history.removeAll { !fm.fileExists(atPath: $0.currentURL.path) }
        if history.count != before {
            store.save(history)
            DebugLog.write("pruned \(before - history.count) missing items")
        }
    }

    private static let welcomeKey = "didShowWelcome"

    func start() {
        DebugLog.trimIfNeeded()
        DebugLog.write("=== START, bundle: \(Bundle.main.bundleURL.path)")
        BackgroundCursor.enable()
        FrontAppTracker.shared.start()
        WindowManager.shared.installCloseShortcuts()
        // Модели распознавания не грузим заранее — только при первом скрине (экономит память).
        registerHotKey()
        ShakeDetector.shared.onShake = { AppState.shared.shelf.show() }
        ShakeDetector.shared.setEnabled(shakeToShow)
        startUpdateChecks()
        if UserDefaults.standard.bool(forKey: Self.welcomeKey) {
            startWatching()
        } else {
            showWelcome()
        }
    }

    // MARK: Автообновление (у друзей)

    var availableUpdate: AvailableUpdate?
    var installingUpdate = false
    var updateStatus: Phrase?
    /// Ошибка установки — показывается в окне обновления.
    var updateInstallError: Phrase?
    var checkUpdates: Bool = UserDefaults.standard.object(forKey: "checkUpdates") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(checkUpdates, forKey: "checkUpdates")
            startUpdateChecks()
        }
    }
    var currentVersion: String { Updater.currentVersion }

    private enum UpdateKeys {
        static let skipped = "skippedUpdateVersion"
        static let remindAfter = "updateRemindAfter"
    }

    @ObservationIgnored private var updateScheduler: NSBackgroundActivityScheduler?

    /// Раз в день через системный планировщик (macOS сама выбирает удобный момент).
    func startUpdateChecks() {
        updateScheduler?.invalidate()
        updateScheduler = nil
        guard !isDeveloperBuild, checkUpdates else { return }

        Task { await checkForUpdates() }

        let scheduler = NSBackgroundActivityScheduler(identifier: "com.daniil.screenshelf.updatecheck")
        scheduler.repeats = true
        scheduler.interval = 24 * 60 * 60
        scheduler.tolerance = 60 * 60
        scheduler.qualityOfService = .utility
        scheduler.schedule { completion in
            Task { @MainActor in
                await AppState.shared.checkForUpdates()
                completion(.finished)
            }
        }
        updateScheduler = scheduler
    }

    /// manual — человек сам нажал «Проверить». alertIfNone — ответить окошком (из меню),
    /// а не строкой статуса (в настройках).
    func checkForUpdates(manual: Bool = false, alertIfNone: Bool = false) async {
        if manual { updateStatus = Phrase("Проверяю…", "Checking…") }
        do {
            let update = try await Updater.checkLatest()
            availableUpdate = update
            if manual {
                updateStatus = update == nil ? Phrase("У тебя последняя версия", "You’re up to date") : nil
                if update != nil {
                    showUpdateWindow()
                } else if alertIfNone {
                    showUpdateAlert(
                        tr("У тебя последняя версия", "You’re up to date"),
                        tr("ScreenShelf \(currentVersion) — самая свежая.", "ScreenShelf \(currentVersion) is the latest version.")
                    )
                }
            } else if let update, shouldRemind(about: update) {
                showUpdateWindow()
            }
        } catch {
            DebugLog.write("update check failed: \(error)")
            if manual {
                updateStatus = Phrase("Не получилось проверить — нет интернета?", "Couldn’t check — are you offline?")
                if alertIfNone {
                    showUpdateAlert(
                        tr("Не получилось проверить обновления", "Couldn’t check for updates"),
                        tr("Проверь интернет и попробуй ещё раз.", "Check your connection and try again.")
                    )
                }
            }
        }
    }

    /// Сам показываем окно, только если человек не пропустил эту версию и не просил напомнить позже.
    private func shouldRemind(about update: AvailableUpdate) -> Bool {
        let d = UserDefaults.standard
        if d.string(forKey: UpdateKeys.skipped) == update.version { return false }
        if let until = d.object(forKey: UpdateKeys.remindAfter) as? Date, until > Date() { return false }
        return true
    }

    /// Окно «Доступна ScreenShelf X»: что нового и кнопки.
    func showUpdateWindow() {
        guard availableUpdate != nil else { return }
        if !installingUpdate { updateInstallError = nil }
        WindowManager.shared.show(
            id: "update",
            title: nil,
            size: CGSize(width: 460, height: 400),
            onClose: { AppState.shared.postponeUpdateReminder() }
        ) {
            UpdateView().environment(self)
        }
    }

    /// «Напомнить позже» — снова покажем примерно через сутки.
    func remindLater() {
        postponeUpdateReminder()
        WindowManager.shared.close(id: "update")
    }

    /// «Пропустить» — эту версию больше не предлагаем сами (в меню она всё равно видна).
    func skipUpdate() {
        if let version = availableUpdate?.version {
            UserDefaults.standard.set(version, forKey: UpdateKeys.skipped)
        }
        WindowManager.shared.close(id: "update")
    }

    func postponeUpdateReminder() {
        guard !installingUpdate else { return }
        UserDefaults.standard.set(Date().addingTimeInterval(20 * 60 * 60), forKey: UpdateKeys.remindAfter)
    }

    func installUpdate() {
        guard let update = availableUpdate, !installingUpdate else { return }
        installingUpdate = true
        updateStatus = nil
        updateInstallError = nil
        DebugLog.write("update \(update.version): installing")
        Task {
            do {
                try await Updater.install(update)
                DebugLog.write("update \(update.version): handed off, quitting")
                NSApplication.shared.terminate(nil)
            } catch {
                DebugLog.write("update \(update.version) failed: \(error)")
                installingUpdate = false
                let message = (error as? PhraseError)?.phrase
                    ?? Phrase("Не удалось обновиться — попробуй позже.", "Couldn’t update. Try again later.")
                updateInstallError = message
                updateStatus = message
            }
        }
    }

    private func showUpdateAlert(_ title: String, _ text: String) {
        DispatchQueue.main.async {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = text
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    // MARK: Приветствие

    func showWelcome() {
        WindowManager.shared.show(
            id: "welcome",
            title: nil,
            size: CGSize(width: 440, height: 640),
            onClose: { AppState.shared.finishWelcome() }
        ) {
            WelcomeView().environment(self)
        }
    }

    /// После приветствия начинаем следить за папкой (тут macOS спросит доступ)
    /// и показываем полочку, чтобы человек сразу её увидел.
    func finishWelcome() {
        guard !UserDefaults.standard.bool(forKey: Self.welcomeKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.welcomeKey)
        WindowManager.shared.close(id: "welcome")
        startWatching()
        shelf.show()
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
                self?.problem = Phrase("Папка скриншотов пропала", "The screenshots folder is missing")
            }
        )
        watcher = newWatcher
        let started = newWatcher.start()
        DebugLog.write("watcher started: \(started)")
        startArchiveChecks()
        if started {
            problem = nil
            Log.watcher.info("Watching \(self.watchedFolder.path, privacy: .public)")
        } else {
            problem = Phrase("Нет доступа к папке скриншотов", "No access to the screenshots folder")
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
        quietNow = quietInFullScreen && FullScreenDetector.isFullScreen(bundleID: app?.bundleID)
        if quietNow {
            DebugLog.write("quiet: full-screen app, shelf stays hidden")
        }
        // Полочка всплывает сразу, не дожидаясь обработки.
        if !pausePopup && !quietNow {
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
        hasNewScreens = true
        history.insert(item, at: 0)
        history = HistoryStore.trimmed(history)
        store.save(history)
        if !item.failed {
            namedCount += 1
        }
        if autoCopyNew, !item.failed, !item.isVideo {
            copy(item)
        }
        if !pausePopup && !quietNow {
            shelf.show()
            DebugLog.write("shelf shown")
        }
        shelf.relayoutSoon()
    }

    // MARK: Действия

    /// Что сейчас видно на полочке: обычный список или результаты поиска по всей истории.
    var visibleShelfItems: [HistoryItem] {
        let query = shelf.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard shelf.searching, !query.isEmpty else { return shelfItems }
        let pinnedFirst = history.filter(\.isPinned) + history.filter { !$0.isPinned }
        return pinnedFirst.filter { matches($0, query: query) }
    }

    /// Поиск: имя файла, приложение и распознанный текст (без учёта регистра и ё/е).
    func matches(_ item: HistoryItem, query: String) -> Bool {
        item.displayName.localizedStandardContains(query)
            || (item.app?.localizedStandardContains(query) ?? false)
            || (item.searchText?.localizedStandardContains(query) ?? false)
    }

    /// Окно «История»: все скрины сеткой.
    func showHistory() {
        WindowManager.shared.show(
            id: "history",
            title: Phrase("История", "History"),
            size: CGSize(width: 1060, height: 680),
            resizable: true,
            toolbar: true,
            onClose: { HistoryBrowser.shared.reset() }
        ) {
            HistoryView().environment(self)
        }
    }

    /// Готовые (не в обработке и без ошибки) скрины на полочке.
    var readyShelfItems: [HistoryItem] {
        visibleShelfItems.filter { !$0.failed && !isPending($0) }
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

    /// Красивый скрин: фон, скругление и тень. Новый файл появляется на полочке и сразу в буфере.
    func beautify(_ item: HistoryItem, style: BeautyStyle? = nil) {
        guard !item.isVideo else { return }
        let chosen = style ?? beautyStyle
        beautyStyle = chosen
        let source = item.currentURL
        Task {
            let rendered = await Task.detached(priority: .userInitiated) {
                try? Beautifier.render(source, style: chosen)
            }.value
            guard let url = rendered else {
                Log.files.error("Beautify failed")
                return
            }
            let made = HistoryItem(
                originalName: url.lastPathComponent,
                currentURL: url,
                category: item.category,
                app: item.app,
                date: Date(),
                isVideo: false,
                duration: nil
            )
            history.insert(made, at: 0)
            history = HistoryStore.trimmed(history)
            store.save(history)
            copy(made)
            shelf.show()
            shelf.relayoutSoon()
        }
    }

    // MARK: Редактор

    private func editorID(_ id: UUID) -> String { "editor-\(id.uuidString)" }

    func openEditor(_ item: HistoryItem) {
        guard !item.isVideo, !item.failed else { return }
        let current = history.first { $0.id == item.id } ?? item
        guard let model = EditorModel(item: current) else {
            Log.files.error("Editor: cannot load image")
            return
        }
        shelf.hold(editorID(current.id))

        // Окно под размер скрина, но не больше 85% экрана.
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
        let chrome = CGSize(width: 56, height: 130)
        let factor = min(
            1,
            (screen.width * 0.85 - chrome.width) / model.pointSize.width,
            (screen.height * 0.85 - chrome.height) / model.pointSize.height
        )
        let size = CGSize(
            width: max(1120, model.pointSize.width * factor + chrome.width),
            height: max(560, model.pointSize.height * factor + chrome.height)
        )

        WindowManager.shared.show(
            id: editorID(current.id),
            title: Phrase(verbatim: current.displayName),
            size: size,
            resizable: true,
            shouldClose: { AppState.shared.confirmCloseEditor(model) },
            onKey: { model.handleToolKey($0) },
            onClose: { AppState.shared.shelf.release(AppState.shared.editorID(model.item.id)) }
        ) {
            EditorView(model: model).environment(self)
        }
    }

    func closeEditor(_ model: EditorModel) {
        WindowManager.shared.close(id: editorID(model.item.id))
    }

    /// «Отмена» в редакторе: если есть правки — сначала спросим.
    func cancelEditing(_ model: EditorModel) {
        WindowManager.shared.requestClose(id: editorID(model.item.id))
    }

    /// true — окно можно закрыть. Есть несохранённые правки — показываем вопрос и пока не закрываем.
    private func confirmCloseEditor(_ model: EditorModel) -> Bool {
        guard model.hasUnsavedWork, !model.saving,
              let window = WindowManager.shared.window(id: editorID(model.item.id)) else { return true }
        guard window.attachedSheet == nil else { return false }
        let alert = NSAlert()
        alert.messageText = tr("Сохранить правки?", "Save your changes?")
        alert.informativeText = tr(
            "Если не сохранить, всё, что ты добавил на скрин, пропадёт.",
            "If you don’t save, everything you added to the screenshot will be lost."
        )
        alert.addButton(withTitle: tr("Сохранить", "Save"))
        alert.addButton(withTitle: tr("Отмена", "Cancel")).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: tr("Не сохранять", "Don’t Save")).hasDestructiveAction = true
        alert.beginSheetModal(for: window) { response in
            switch response {
            case .alertFirstButtonReturn: AppState.shared.finishEditing(model)
            case .alertThirdButtonReturn: AppState.shared.closeEditor(model)
            default: break
            }
        }
        return false
    }

    /// Сохраняет то, что видно в редакторе, поверх скрина (оригинал — в резервной копии),
    /// запоминает правки, чтобы их можно было поменять позже, и кладёт результат в буфер.
    func finishEditing(_ model: EditorModel) {
        guard !model.saving else { return }
        model.prepareForSave()
        let current = history.first { $0.id == model.item.id } ?? model.item
        guard model.dirty else {
            closeEditor(model)
            return
        }
        model.saving = true
        model.errorText = nil
        let document = model.document
        let input = Unchecked(value: (model.base, model.properties))
        let unit = model.unit
        Task {
            let saved = await Task.detached(priority: .userInitiated) { () -> Bool in
                let (base, properties) = input.value
                do {
                    try EditBackup.saveIfNeeded(current.id, from: current.currentURL)
                    guard let image = EditorRenderer.render(base: base, document: document, unit: unit)
                    else { return false }
                    try EditorRenderer.write(image, over: current.currentURL, sourceProperties: properties)
                    EditBackup.saveDocument(document, for: current.id)
                    return true
                } catch {
                    return false
                }
            }.value
            model.saving = false
            guard saved else {
                model.errorText = Phrase("Не получилось сохранить — скрин не изменён",
                                         "Couldn’t save — screenshot unchanged")
                return
            }
            closeEditor(model)
            await refreshThumbnail(current)
            copy(current)
            shelf.show()
        }
    }

    func hasEditBackup(_ item: HistoryItem) -> Bool {
        EditBackup.exists(item.id)
    }

    func restoreEdit(_ item: HistoryItem) {
        do {
            try EditBackup.restore(item.id, to: item.currentURL)
            Task { await refreshThumbnail(item) }
        } catch {
            Log.files.error("Restore failed: \(error.localizedDescription, privacy: .public)")
        }
    }

    private func refreshThumbnail(_ item: HistoryItem) async {
        if let image = await Thumbnailer.thumbnail(for: item) {
            shelf.thumbnails[item.id] = image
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
        // Следующая карточка подъедет под курсор — сразу показываем на ней кнопки.
        if shelf.hoveringID == item.id {
            let visible = visibleShelfItems
            let index = visible.firstIndex { $0.id == item.id }
            shelf.hoveringID = index.flatMap { visible.indices.contains($0 + 1) ? visible[$0 + 1].id : nil }
        }
        // Файла уже нет — просто убираем запись.
        EditBackup.remove(item.id)
        guard FileManager.default.fileExists(atPath: item.currentURL.path) else {
            history.removeAll { $0.id == item.id }
            shelf.selection.remove(item.id)
            store.save(history)
            shelf.relayoutSoon()
            return
        }
        do {
            var resulting: NSURL?
            try FileManager.default.trashItem(at: item.currentURL, resultingItemURL: &resulting)
            history.removeAll { $0.id == item.id }
            shelf.selection.remove(item.id)
            store.save(history)
            shelf.relayoutSoon()
            if let trashed = resulting {
                lastTrashed = (item, trashed as URL)
                shelf.showToast(Phrase("В корзине: \(item.title)", "Moved to Trash: \(item.title)"), symbol: "trash",
                                actionTitle: Phrase("Вернуть", "Undo")) { AppState.shared.undoTrash() }
            }
        } catch {
            Log.files.error("Trash failed: \(error.localizedDescription, privacy: .public)")
            shelf.showToast(Phrase("Не получилось удалить — файл на месте", "Couldn’t delete — the file is still there"), symbol: "exclamationmark.triangle")
        }
    }

    // MARK: Архив (1.9)

    @ObservationIgnored private var archiveScheduler: NSBackgroundActivityScheduler?

    /// Папка архива — рядом со скринами, внутри той же папки.
    var archiveFolder: URL {
        FileOrganizer.archiveFolder(in: watchedFolder, language: language)
    }

    /// Проверка при запуске и потом несколько раз в день через системный планировщик (без таймеров).
    func startArchiveChecks() {
        archiveScheduler?.invalidate()
        archiveScheduler = nil
        guard archiveAfterDays > 0 else { return }
        archiveOldScreens()
        let scheduler = NSBackgroundActivityScheduler(identifier: "com.daniil.screenshelf.archive")
        scheduler.repeats = true
        scheduler.interval = 6 * 60 * 60
        scheduler.tolerance = 60 * 60
        scheduler.qualityOfService = .utility
        scheduler.schedule { completion in
            Task { @MainActor in
                AppState.shared.archiveOldScreens()
                completion(.finished)
            }
        }
        archiveScheduler = scheduler
    }

    /// Переносит в архив незакреплённые скрины старше срока. Ничего не удаляет.
    /// Трогает только файлы, которые лежат прямо в папке скриншотов (не те, что ты сам переложил).
    func archiveOldScreens() {
        guard archiveAfterDays > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(archiveAfterDays) * 24 * 60 * 60)
        let root = watchedFolder.standardizedFileURL.path
        let fm = FileManager.default
        var moved = 0
        for index in history.indices {
            let item = history[index]
            guard !item.isPinned, !item.failed, item.date < cutoff,
                  item.currentURL.deletingLastPathComponent().standardizedFileURL.path == root,
                  fm.fileExists(atPath: item.currentURL.path)
            else { continue }
            do {
                let url = try FileOrganizer.move(item.currentURL, toDir: archiveFolder, base: item.baseName)
                history[index].currentURL = url
                moved += 1
            } catch {
                Log.files.error("Archive failed: \(error.localizedDescription, privacy: .public)")
            }
        }
        guard moved > 0 else { return }
        store.save(history)
        DebugLog.write("archived \(moved) old screens")
    }

    func openArchive() {
        try? FileManager.default.createDirectory(at: archiveFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(archiveFolder)
    }

    /// ≈ 10 секунд на ручное переименование одного скрина.
    var savedMinutes: Int { namedCount * 10 / 60 }

    // MARK: Новое в 1.8

    @ObservationIgnored private var lastTrashed: (item: HistoryItem, trashURL: URL)?

    /// «Вернуть» после удаления: файл из корзины обратно на место и на полочку.
    func undoTrash() {
        guard let last = lastTrashed else { return }
        lastTrashed = nil
        let original = last.item.currentURL
        let destination = FileOrganizer.uniqueURL(
            in: original.deletingLastPathComponent(),
            base: original.deletingPathExtension().lastPathComponent,
            ext: original.pathExtension
        )
        do {
            try FileManager.default.moveItem(at: last.trashURL, to: destination)
            var restored = last.item
            restored.currentURL = destination
            let index = history.firstIndex { $0.date < restored.date } ?? history.count
            history.insert(restored, at: index)
            store.save(history)
            shelf.show()
            shelf.relayoutSoon()
        } catch {
            Log.files.error("Undo trash failed: \(error.localizedDescription, privacy: .public)")
            shelf.showToast(Phrase("Не получилось вернуть — файл остался в Корзине", "Couldn’t restore — the file is still in the Trash"), symbol: "exclamationmark.triangle")
        }
    }

    /// Картинки и видео, брошенные на полочку из Finder или другого приложения.
    /// Файлы не переименовываются и не переносятся — полочка просто держит их под рукой.
    func addDropped(_ urls: [URL]) {
        let known = Set(history.map { $0.currentURL.standardizedFileURL.path })
        let supported = urls.filter { url in
            url.isFileURL && InboxWatcher.supported.contains(url.pathExtension.lowercased())
        }
        if supported.isEmpty, !urls.isEmpty {
            shelf.showToast(Phrase("Полочка берёт только картинки и видео", "The shelf only takes images and videos"), symbol: "exclamationmark.circle")
            return
        }
        let fresh = supported.filter { !known.contains($0.standardizedFileURL.path) }
        guard !fresh.isEmpty else { return }
        for url in fresh {
            let ext = url.pathExtension.lowercased()
            history.insert(HistoryItem(
                originalName: url.lastPathComponent,
                currentURL: url,
                category: .other,
                app: nil,
                date: Date(),
                isVideo: ext == "mov" || ext == "mp4",
                duration: nil
            ), at: 0)
        }
        history = HistoryStore.trimmed(history)
        store.save(history)
        let files = Phrase.count(fresh.count, ru: ("файл", "файла", "файлов"), en: ("file", "files"))
        shelf.showToast(
            Phrase("На полочке: +\(files.ru)", "Added \(files.en) to the shelf"),
            symbol: "tray.and.arrow.down"
        )
        shelf.relayoutSoon()
    }

    /// «Службы» → «ScreenShelf: скрыть личное» для любых картинок из Finder:
    /// кладём их на полочку и размываем личное (оригиналы — в резервной копии).
    func redactFromService(_ urls: [URL]) {
        addDropped(urls)
        let paths = Set(urls.map { $0.standardizedFileURL.path })
        let items = history.filter { !$0.isVideo && paths.contains($0.currentURL.standardizedFileURL.path) }
        guard !items.isEmpty else { return }
        shelf.show()
        for item in items.prefix(10) {
            redactPrivate(item)
        }
    }

    /// Закрепить наверху / открепить. Закреплённые не вытесняются новыми скринами.
    func togglePin(_ item: HistoryItem) {
        guard let index = history.firstIndex(where: { $0.id == item.id }) else { return }
        history[index].pinned = history[index].isPinned ? nil : true
        store.save(history)
        shelf.relayoutSoon()
    }

    /// «Скрыть личное»: размывает номера карт, телефоны, почты, суммы и токены.
    /// Это обычные правки: оригинал в резервной копии, поправить можно в редакторе.
    func redactPrivate(_ item: HistoryItem) {
        guard !item.isVideo, !item.failed else { return }
        let current = history.first { $0.id == item.id } ?? item
        let id = current.id
        let url = current.currentURL
        shelf.showToast(Phrase("Ищу личное на скрине…", "Looking for private info…"), symbol: "eye.slash")
        Task {
            let outcome = await Task.detached(priority: .userInitiated) { () -> Int? in
                try? Redactor.apply(itemID: id, url: url)
            }.value
            guard let count = outcome else {
                shelf.showToast(Phrase("Не получилось — скрин не изменён", "Something went wrong — screenshot unchanged"), symbol: "exclamationmark.triangle")
                return
            }
            guard count > 0 else {
                shelf.showToast(Phrase("Личного не нашёл — скрин не изменён", "No private info found — screenshot unchanged"), symbol: "checkmark.shield")
                return
            }
            await refreshThumbnail(current)
            copy(current)
            shelf.showToast(
                Phrase("Скрыто: \(count) · скрин в буфере", "\(count) hidden · screenshot copied"),
                symbol: "eye.slash",
                actionTitle: Phrase("Поправить", "Adjust")
            ) { AppState.shared.openEditor(current) }
        }
    }

    /// Переводит текст со скрина на язык интерфейса (а если он уже на нём — на второй язык) системным переводчиком, без сети.
    func translateText(_ item: HistoryItem) {
        guard !item.isVideo, !item.failed else { return }
        shelf.showToast(Phrase("Перевожу…", "Translating…"), symbol: "character.bubble")
        let url = item.currentURL
        Task {
            let extracted = await OCRService.extract(url: url)
            do {
                let result = try await ScreenTranslator.translate(extracted.text, language: language)
                shelf.toast = nil
                showTranslation(result)
            } catch {
                let message = (error as? PhraseError)?.phrase
                    ?? Phrase("Не получилось перевести", "Couldn’t translate")
                Log.ocr.error("Translate failed: \(error.localizedDescription, privacy: .public)")
                shelf.showToast(message, symbol: "exclamationmark.circle")
            }
        }
    }

    private func showTranslation(_ result: ScreenTranslator.Result) {
        shelf.hold("dialog")
        defer { shelf.release("dialog") }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = tr("Перевод: \(result.sourceName) → \(result.targetName)",
                               "Translation: \(result.sourceName) → \(result.targetName)")
        alert.informativeText = String(result.text.prefix(2000))
        alert.addButton(withTitle: tr("Скопировать", "Copy"))
        alert.addButton(withTitle: tr("Закрыть", "Close"))
        if alert.runModal() == .alertFirstButtonReturn {
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(result.text, forType: .string)
            shelf.showToast(Phrase("Перевод скопирован", "Translation copied"), symbol: "doc.on.clipboard")
        }
    }

    /// Запись экрана → GIF рядом с ней, сразу в буфере (как файл, чтобы анимация не потерялась).
    func makeGIF(_ item: HistoryItem) {
        guard item.isVideo, !item.failed else { return }
        shelf.showToast(Phrase("Делаю GIF…", "Making GIF…"), symbol: "film.stack")
        let url = item.currentURL
        Task {
            let made = await Task.detached(priority: .userInitiated) {
                try? await GIFMaker.make(from: url)
            }.value
            guard let made else {
                shelf.showToast(Phrase("Не получилось сделать GIF", "Couldn’t make the GIF"), symbol: "exclamationmark.triangle")
                return
            }
            let gif = HistoryItem(
                originalName: made.url.lastPathComponent,
                currentURL: made.url,
                category: item.category,
                app: item.app,
                date: Date(),
                isVideo: false,
                duration: nil
            )
            history.insert(gif, at: 0)
            history = HistoryStore.trimmed(history)
            store.save(history)
            copyFiles([gif])
            shelf.showToast(
                made.trimmed
                    ? Phrase("GIF готов: первые 15 секунд, в буфере", "GIF copied — first 15 seconds")
                    : Phrase("GIF готов и скопирован", "GIF copied"),
                symbol: "checkmark.circle.fill"
            )
            shelf.relayoutSoon()
        }
    }

    /// Распознаёт весь текст на скрине и кладёт его в буфер.
    func copyText(_ item: HistoryItem) {
        guard !item.isVideo, !item.failed else { return }
        shelf.showToast(Phrase("Распознаю текст…", "Reading text…"), symbol: "text.viewfinder")
        let url = item.currentURL
        Task {
            let result = await OCRService.extract(url: url)
            let text = result.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else {
                shelf.showToast(Phrase("Текста на скрине не нашлось", "No text found in this screenshot"), symbol: "exclamationmark.circle")
                return
            }
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
            let words = Phrase.count(text.split(whereSeparator: { $0.isWhitespace }).count,
                                     ru: ("слово", "слова", "слов"), en: ("word", "words"))
            shelf.showToast(
                Phrase("Текст скопирован · \(words.ru)", "Text copied · \(words.en)"),
                symbol: "doc.on.clipboard"
            )
        }
    }

    /// Ищет ссылки в тексте и QR-коды. Ничего не открывает без подтверждения.
    func findLinks(_ item: HistoryItem) {
        guard !item.isVideo, !item.failed else { return }
        shelf.showToast(Phrase("Ищу ссылки и QR-коды…", "Looking for links and QR codes…"), symbol: "qrcode.viewfinder")
        let url = item.currentURL
        Task {
            let result = await OCRService.extract(url: url)
            guard !result.links.isEmpty else {
                shelf.showToast(Phrase("Ссылок и QR-кодов не нашлось", "No links or QR codes found"), symbol: "exclamationmark.circle")
                return
            }
            shelf.toast = nil
            confirmOpen(result.links)
        }
    }

    private func confirmOpen(_ links: [URL]) {
        guard let firstLink = links.first else { return }
        shelf.hold("dialog")
        defer { shelf.release("dialog") }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = links.count == 1
            ? tr("Открыть ссылку?", "Open this link?")
            : tr("Нашёл ссылок: \(links.count)", "Found \(links.count) links")
        alert.informativeText = links.prefix(6).map(\.absoluteString).joined(separator: "\n")
        alert.addButton(withTitle: links.count == 1 ? tr("Открыть", "Open") : tr("Открыть первую", "Open First"))
        alert.addButton(withTitle: links.count == 1 ? tr("Скопировать", "Copy") : tr("Скопировать все", "Copy All"))
        alert.addButton(withTitle: tr("Отмена", "Cancel"))
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            NSWorkspace.shared.open(firstLink)
        case .alertSecondButtonReturn:
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.setString(links.map(\.absoluteString).joined(separator: "\n"), forType: .string)
            shelf.showToast(Phrase("Скопировано", "Copied"), symbol: "doc.on.clipboard")
        default:
            break
        }
    }

    /// Склеивает выбранные скрины (от старых к новым) в одну длинную картинку.
    func stitch(_ items: [HistoryItem]) {
        let images = items.filter { !$0.isVideo && !$0.failed }.sorted { $0.date < $1.date }
        guard images.count >= 2, let first = images.first else { return }
        let urls = images.map(\.currentURL)
        let count = min(images.count, Stitcher.maxCount)
        let shots = Phrase.screenshots(count)
        shelf.showToast(Phrase("Склеиваю \(shots.ru)…", "Stitching \(shots.en)…"),
                        symbol: "rectangle.stack")
        Task {
            let made = await Task.detached(priority: .userInitiated) {
                try? Stitcher.stitch(urls)
            }.value
            guard let url = made else {
                shelf.showToast(Phrase("Не получилось склеить", "Couldn’t stitch the screenshots"), symbol: "exclamationmark.triangle")
                return
            }
            let item = HistoryItem(
                originalName: url.lastPathComponent,
                currentURL: url,
                category: first.category,
                app: first.app,
                date: Date(),
                isVideo: false,
                duration: nil
            )
            history.insert(item, at: 0)
            history = HistoryStore.trimmed(history)
            store.save(history)
            shelf.selection = []
            copy(item)
            shelf.showToast(Phrase("Склеено и скопировано в буфер", "Stitched and copied"), symbol: "checkmark.circle.fill")
            shelf.relayoutSoon()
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
            shelf.showToast(Phrase("Не получилось переименовать — файл не изменён", "Couldn’t rename — the file is unchanged"), symbol: "exclamationmark.triangle")
        }
    }

    // MARK: Обновление

    var buildTime: String {
        (Bundle.main.object(forInfoDictionaryKey: "ScreenShelfBuilt") as? String)?
            .replacingOccurrences(of: "-", with: " ") ?? "—"
    }

    /// Пункты разработки видны только в сборке с исходниками (у тебя), не у друзей.
    var isDeveloperBuild: Bool { projectURL != nil }

    func openDebugLog() {
        NSWorkspace.shared.open(DebugLog.url)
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
        lastLogName = "update.log"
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

    @ObservationIgnored private var lastLogName = "update.log"

    func openUpdateLog() {
        guard let project = projectURL else { return }
        NSWorkspace.shared.open(project.appendingPathComponent(lastLogName))
    }

    var releaseStatus: String?

    /// Спрашивает «что нового» и выпускает обновление для друзей.
    func promptRelease() {
        guard !updating, projectURL != nil else { return }
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Выпустить обновление"
        alert.informativeText = "Коротко: что нового? Это будет видно на GitHub."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
        field.placeholderString = "Например: новые цвета полочки"
        alert.accessoryView = field
        alert.addButton(withTitle: "Выпустить")
        alert.addButton(withTitle: "Отмена")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let notes = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        releaseUpdate(notes: notes.isEmpty ? "Обновление ScreenShelf" : notes)
    }

    /// Новая версия: номер +0.1, сборка, код на GitHub, ScreenShelf.zip в Releases.
    private func releaseUpdate(notes: String) {
        guard let project = projectURL else { return }
        updating = true
        updateError = nil
        releaseStatus = nil
        lastLogName = "release.log"
        Task {
            let status = await Self.runScript("release.sh", arguments: [notes], project: project, log: "release.log")
            updating = false
            if status == 0 {
                releaseStatus = "Обновление выпущено ✓"
            } else {
                updateError = "Выпуск не удался"
            }
        }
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
        shelf.hold("settings")
        WindowManager.shared.showTabs(
            id: "settings",
            title: Phrase("Настройки", "Settings"),
            tabs: SettingsTab.allCases.map { tab in
                let controller = NSHostingController(rootView: SettingsView(tab: tab).environment(self))
                controller.sizingOptions = .preferredContentSize
                let item = NSTabViewItem(viewController: controller)
                item.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: nil)
                return (tab.title, item)
            },
            onClose: { AppState.shared.shelf.release("settings") }
        )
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
            loginError = Phrase("Не получилось: \(error.localizedDescription)",
                                "Something went wrong: \(error.localizedDescription)")
        }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func registerHotKey() {
        hotKey = nil
        hotKey = HotKey(keyCode: hotKeyPreset.keyCode, modifiers: hotKeyPreset.modifiers) { [weak self] in
            self?.shelf.toggle()
        }
        hotKeyError = hotKey == nil
            ? Phrase("Это сочетание уже занято другим приложением", "Another app already uses this shortcut")
            : nil
        registerCopyHotKey()
    }

    func registerCopyHotKey() {
        copyHotKey = nil
        copyHotKeyError = nil
        guard copyLastHotKeyOn else { return }
        copyHotKey = HotKey(
            id: 2,
            keyCode: HotKeyCombo.cKey,
            modifiers: HotKeyCombo.optionShift
        ) { [weak self] in
            self?.copyLastScreen()
        }
        if copyHotKey == nil {
            copyHotKeyError = Phrase("⌥⇧C уже занято другим приложением", "Another app already uses ⌥⇧C")
        }
    }

    /// Последний готовый скрин (не видео) — в буфер, с короткой плашкой, если полочка открыта.
    func copyLastScreen() {
        guard let last = history.first(where: { !$0.failed && !$0.isVideo }) else {
            NSSound.beep()
            return
        }
        copy(last)
        if shelf.isVisible {
            shelf.showToast(Phrase("Скопирован: \(last.title)", "Copied: \(last.title)"), symbol: "doc.on.clipboard")
        }
    }

    /// Собирает выбранные скрины (от старых к новым) в один PDF рядом с первым.
    func exportPDF(_ items: [HistoryItem]) {
        let images = items.filter { !$0.isVideo && !$0.failed }.sorted { $0.date < $1.date }
        guard !images.isEmpty else { return }
        let urls = images.map(\.currentURL)
        shelf.showToast(Phrase("Собираю PDF…", "Making PDF…"), symbol: "doc.richtext")
        Task {
            let made = await Task.detached(priority: .userInitiated) {
                try? PDFExporter.export(urls)
            }.value
            guard let url = made else {
                shelf.showToast(Phrase("Не получилось собрать PDF", "Couldn’t make the PDF"), symbol: "exclamationmark.triangle")
                return
            }
            shelf.selection = []
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            pasteboard.writeObjects([url as NSURL])
            shelf.showToast(Phrase("PDF готов и скопирован: \(url.lastPathComponent)", "PDF copied: \(url.lastPathComponent)"),
                            symbol: "doc.richtext", actionTitle: Phrase("Показать", "Show")) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }
    }
}
