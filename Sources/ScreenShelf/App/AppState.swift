import AppKit
import ImageIO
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

    // MARK: Language

    /// Interface language. Applies instantly: SwiftUI redraws itself, WindowManager updates window titles.
    var language: AppLanguage {
        didSet {
            guard language != oldValue else { return }
            UserDefaults.standard.set(language.rawValue, forKey: Keys.language)
            AppLanguage.updateMirror(language)
            WindowManager.shared.languageChanged()
        }
    }

    /// Custom color from the palette.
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

    /// Final shelf color (nil means no tint).
    var shelfTintColor: Color? {
        shelfTint == .custom ? customTint : shelfTint.color
    }

    // MARK: Shelf appearance

    var shelfTint: ShelfTint {
        didSet {
            UserDefaults.standard.set(shelfTint.rawValue, forKey: Keys.shelfTint)
            shelf.applyTint()
            previewShelf()
        }
    }
    /// 1 is clear glass, 0 is opaque.
    var shelfTransparency: Double {
        didSet {
            UserDefaults.standard.set(shelfTransparency, forKey: Keys.shelfTransparency)
            previewShelf()
        }
    }

    /// While Settings is open, keep the shelf visible so changes can be seen.
    func previewShelf() {
        guard shelf.holdOpen else { return }
        if !shelf.isVisible {
            shelf.show()
        }
    }

    // MARK: Shelf size

    static let shelfWidthRange: ClosedRange<Double> = 280...440
    static let defaultShelfWidth: Double = 340
    /// List height: 2 to 8 cards.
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

    /// The folder where macOS saves screenshots (changed in ⌘⇧5 → Options).
    var watchedFolder: URL = ScreencaptureSettings.current().screenshots
    /// Why new screenshots can't reach the shelf (nil when all is well).
    var folderProblem: FolderProblem?
    /// The folder picked in the welcome window. nil keeps the one macOS already uses.
    var welcomeFolder: URL?
    var history: [HistoryItem] = []
    /// There are screenshots the user hasn't seen yet (dot on the icon).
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
    /// How many screenshots ScreenShelf has named so far (for statistics).
    var namedCount: Int = UserDefaults.standard.integer(forKey: "namedCount") {
        didSet { UserDefaults.standard.set(namedCount, forKey: "namedCount") }
    }
    /// Days before unpinned screenshots move to the archive (0 means never).
    var archiveAfterDays: Int = UserDefaults.standard.integer(forKey: "archiveAfterDays") {
        didSet {
            UserDefaults.standard.set(archiveAfterDays, forKey: "archiveAfterDays")
            startArchiveChecks()
        }
    }
    /// Global ⌥⇧C: copy the latest screenshot without opening the shelf.
    var copyLastHotKeyOn: Bool = UserDefaults.standard.bool(forKey: "copyLastHotKey") {
        didSet {
            UserDefaults.standard.set(copyLastHotKeyOn, forKey: "copyLastHotKey")
            registerCopyHotKey()
        }
    }
    var copyHotKeyError: Phrase?
    /// Don't pop up over full-screen apps (video, presentations).
    var quietInFullScreen: Bool = UserDefaults.standard.bool(forKey: "quietInFullScreen") {
        didSet { UserDefaults.standard.set(quietInFullScreen, forKey: "quietInFullScreen") }
    }
    /// The latest screenshot was taken in a full-screen app, so the shelf stays hidden.
    @ObservationIgnored private var quietNow = false
    /// Shake the mouse while dragging to show the shelf.
    var shakeToShow: Bool = UserDefaults.standard.bool(forKey: "shakeToShow") {
        didSet {
            UserDefaults.standard.set(shakeToShow, forKey: "shakeToShow")
            ShakeDetector.shared.setEnabled(shakeToShow && AppProfile.isReal)
        }
    }
    /// Put every new screenshot on the clipboard right away.
    var autoCopyNew: Bool = UserDefaults.standard.bool(forKey: "autoCopyNew") {
        didSet { UserDefaults.standard.set(autoCopyNew, forKey: "autoCopyNew") }
    }
    /// Hide the shelf from screenshots and screen recordings.
    var hideFromCapture: Bool = UserDefaults.standard.bool(forKey: "hideFromCapture") {
        didSet {
            UserDefaults.standard.set(hideFromCapture, forKey: "hideFromCapture")
            shelf.applySharing()
        }
    }
    /// The last background picked for a styled screenshot.
    var beautyStyle: BeautyStyle = BeautyStyle(
        rawValue: UserDefaults.standard.string(forKey: "beautyStyle") ?? ""
    ) ?? .sunset {
        didSet { UserDefaults.standard.set(beautyStyle.rawValue, forKey: "beautyStyle") }
    }
    /// Screenshots still being processed (shown on the shelf immediately).
    var pending: [HistoryItem] = [] {
        // The last one may also go away without a card: deleted while it was being named.
        didSet { pending.isEmpty ? shelf.scheduleHide() : shelf.cancelHide() }
    }

    static let shelfLimit = 20
    /// Items in progress first, then pinned ones, then the rest by date.
    var shelfItems: [HistoryItem] {
        let pinnedItems = history.filter(\.isPinned)
        let others = history.filter { !$0.isPinned }
        return Array((pending + pinnedItems + others).prefix(Self.shelfLimit))
    }

    func isPending(_ item: HistoryItem) -> Bool {
        pending.contains { $0.id == item.id }
    }
    var hotKeyError: Phrase?
    var updating = false
    var updateError: String?
    var publishing = false
    var publishResult: String?
    var launchAtLogin: Bool = SMAppService.mainApp.status == .enabled
    var loginError: Phrase?

    let shelf = ShelfController()

    @ObservationIgnored private var watchers: [InboxWatcher] = []
    @ObservationIgnored private var captureSettings: ScreencaptureSettings?
    @ObservationIgnored private var captureObserver: ScreencaptureObserver?
    @ObservationIgnored private var folderCheck: Task<Void, Never>?
    @ObservationIgnored private var folderRefresh: Task<Void, Never>?
    @ObservationIgnored private var queue: ProcessingQueue?
    @ObservationIgnored private var hotKey: HotKey?
    @ObservationIgnored private var copyHotKey: HotKey?
    @ObservationIgnored private let store = HistoryStore()

    private init() {
        let d = UserDefaults.standard
        // Welcome was already shown but no language is saved: this is an upgrade from the old Russian-only version.
        let startLanguage = AppLanguage.initial(
            saved: d.string(forKey: Keys.language),
            isUpgrade: d.bool(forKey: Self.welcomeKey),
            systemLanguage: Locale.preferredLanguages.first
        )
        // Save it now, otherwise a new user would look like an upgraded one after the welcome window.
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
        if case .damaged = store.problem { saveHistory() }
        removeOldSearchText()
        pruneMissing()
    }

    /// Without this message, missing screenshots would look like a mistake of the user.
    private func reportHistoryProblem() {
        guard AppProfile.hasInterface, let problem = store.problem else { return }
        DispatchQueue.main.async {
            NSApp.comeForward()
            let alert = NSAlert()
            let text = Self.message(about: problem)
            alert.messageText = text.title.text
            alert.informativeText = text.details.text
            alert.addButton(withTitle: "OK")
            guard case let .damaged(_, copy) = problem else { alert.runModal(); return }
            alert.addButton(withTitle: tr("Показать копию", "Show Copy"))
            if alert.runModal() == .alertSecondButtonReturn { NSWorkspace.shared.activateFileViewerSelecting([copy]) }
        }
    }

    static func message(about problem: HistoryStore.Problem) -> (title: Phrase, details: Phrase) {
        switch problem {
        case let .damaged(lost, _):
            let entries = Phrase.count(max(1, lost), ru: ("запись", "записи", "записей"), en: ("entry", "entries"))
            return (Phrase("Часть истории повреждена", "Part of the history is damaged"),
                    Phrase("Не прочиталось: \(entries.ru). Остальное на месте, сами скрины не тронуты. Копия повреждённого файла сохранена.",
                           "\(entries.en) couldn’t be read. The rest is here, and the screenshots themselves are fine. A copy of the damaged file is kept."))
        case .unreadable:
            let folder = (AppFolder.url.path as NSString).abbreviatingWithTildeInPath
            return (Phrase("История не открывается", "The history can’t be opened"),
                    Phrase("ScreenShelf не может прочитать файл истории и не станет его перезаписывать. Пока это так, новые скрины не останутся в истории после перезапуска. Проверь доступ к папке \(folder) и открой ScreenShelf снова.",
                           "ScreenShelf can’t read its history file and won’t replace it. Until this is fixed, new screenshots won’t stay in the history after a restart. Check access to \(folder) and open ScreenShelf again."))
        }
    }

    static let oldTextKey = "searchTextFollowsEdits"

    /// Once after the update from 2.14.2 or earlier: search text of edited screenshots was read before the edits,
    /// so it may have what they hide. Everything else in the history stays.
    func removeOldSearchText() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: Self.oldTextKey) else { return }
        // The file is there, but nothing came out of it: it could not be read. Try the next time.
        guard !history.isEmpty || !FileManager.default.fileExists(atPath: store.fileURL.path) else { return }
        let old = history.indices.filter { history[$0].searchText != nil && EditBackup.exists(history[$0].id) }
        if !old.isEmpty {
            for index in old { history[index].searchText = nil }
            saveHistory()
            store.flush()
        }
        defaults.set(true, forKey: Self.oldTextKey)
    }

    /// Every way to save the history, so that a new file is remembered at once.
    private func saveHistory() {
        updateFiles()
        store.save(history)
    }

    /// Files renamed or moved in Finder keep their cards and pins. Runs when the shelf or History opens
    /// and when macOS tells about a change in the screenshot folder.
    func followFiles() {
        if updateFiles().changed { store.save(history) }
    }

    /// replaced: items without a file whose name belongs to another item now.
    @discardableResult
    private func updateFiles() -> (changed: Bool, replaced: Set<UUID>) {
        var items = history
        let now = items.map { FileMark($0.currentURL) }
        var known = Set<FileMark>(), moved: [HistoryItem] = [], replaced = Set<UUID>()
        for index in items.indices {
            if items[index].file == nil { items[index].file = now[index] }
            if let file = items[index].file, file == now[index] { known.insert(file) }
        }
        var newFiles: [Int] = []
        for index in items.indices {
            guard let file = items[index].file, file != now[index], !Self.isOnDisconnectedDrive(items[index].currentURL) else { continue }
            switch file.locate(from: items[index].currentURL) {
            case let .found(url) where known.insert(file).inserted:
                items[index].currentURL = url
                moved.append(items[index])
            case .found, .missing:
                newFiles.append(index)
            case .trashed, .unclear:
                break
            }
        }
        // Another app has saved a new file over the old one.
        for index in newFiles {
            guard let file = now[index] else { continue }
            if known.insert(file).inserted { items[index].file = file } else { replaced.insert(items[index].id) }
        }
        let changed = items != history
        if changed { history = items }
        for item in moved {
            EditBackup.remember(item.id, at: item.currentURL)
            FloatingShotController.shared.refresh(item)
        }
        return (changed, replaced)
    }

    /// Removes history items whose files no longer exist on disk.
    func pruneMissing() {
        let (changed, replaced) = updateFiles()
        let gone = Self.missingItems(in: history).union(replaced)
        guard !gone.isEmpty else {
            if changed { store.save(history) }
            return
        }
        history.removeAll { gone.contains($0.id) }
        store.save(history)
        DebugLog.write("pruned \(gone.count) missing items")
    }

    /// Deleted files. If the whole folder is out of reach (renamed, moved, no access), its items stay:
    /// the screenshots are most likely fine and come back together with the folder.
    nonisolated static func missingItems(in items: [HistoryItem]) -> Set<UUID> {
        let fm = FileManager.default
        var folders: [String: Bool] = [:]
        var gone = Set<UUID>()
        for item in items where !fm.fileExists(atPath: item.currentURL.path) {
            let folder = item.currentURL.deletingLastPathComponent().path
            let reachable = folders[folder] ?? canList(folder)
            folders[folder] = reachable
            if reachable, !isOnDisconnectedDrive(item.currentURL) { gone.insert(item.id) }
        }
        return gone
    }

    /// Without access a file can look deleted, so ask whether the folder can really be read.
    nonisolated private static func canList(_ path: String) -> Bool {
        guard let folder = opendir(path) else { return false }
        closedir(folder)
        return true
    }

    func saveBeforeQuit() {
        // Undo doesn't outlive the app, so the originals of deleted screenshots don't either.
        checkOriginals(erase: .all)
        store.flush()
    }

    /// The file isn't gone, its drive is just not connected right now.
    nonisolated static func isOnDisconnectedDrive(_ url: URL) -> Bool {
        let parts = url.standardizedFileURL.pathComponents
        guard parts.count > 3, parts[1] == "Volumes" else { return false }
        return !FileManager.default.fileExists(atPath: "/Volumes/\(parts[2])")
    }

    private static let welcomeKey = "didShowWelcome"

    func start() {
        DebugLog.trimIfNeeded()
        DebugLog.write("=== START, bundle: \(Bundle.main.bundleURL.path)")
        BackgroundCursor.enable()
        FrontAppTracker.shared.start()
        WindowManager.shared.installCloseShortcuts()
        // Once per build. Otherwise the model loads on the first screenshot, not at launch (saves memory).
        OCRService.warmUpIfNeeded()
        registerHotKey()
        ShakeDetector.shared.onShake = { AppState.shared.shelf.show() }
        ShakeDetector.shared.setEnabled(shakeToShow && AppProfile.isReal)
        startUpdateChecks()
        startOriginalChecks()
        observeFolderChanges()
        reportHistoryProblem()
        if UserDefaults.standard.bool(forKey: Self.welcomeKey) || !AppProfile.isReal {
            startWatching()
        } else {
            showWelcome()
        }
    }

    // MARK: Automatic updates

    var availableUpdate: AvailableUpdate?
    var installingUpdate = false
    var checkingUpdate = false
    /// When GitHub last answered, and what went wrong since then.
    private var lastGoodCheck: Date?
    private var checkError: Updater.CheckError?

    func updateStatus(now: Date = Date()) -> UpdateStatus {
        if installingUpdate { return .installing(availableUpdate?.version ?? "") }
        if checkingUpdate { return .checking }
        if let update = availableUpdate { return .available(update.version) }
        if let checkError { return .failed(checkError) }
        // With daily checks turned off, an old answer says nothing about today.
        guard let lastGoodCheck, now.timeIntervalSince(lastGoodCheck) < 2 * Updater.checkInterval else { return .unknown }
        return .latest
    }

    /// Installation error, shown in the update window.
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
        static let lastCheck = "lastUpdateCheck"
        static let found = "foundUpdate"
        static let installing = "installingUpdateVersion"
        static let lastGood = "lastGoodUpdateCheck"
        static let checkError = "updateCheckError"
    }

    @ObservationIgnored private var updateScheduler: NSBackgroundActivityScheduler?

    /// Once a day, however often the app is opened.
    func startUpdateChecks() {
        updateScheduler?.invalidate()
        updateScheduler = nil
        guard AppProfile.isReal else { return }
        restoreFoundUpdate()
        guard checkUpdates else { return }
        if let update = availableUpdate, untilNextUpdateCheck() > 0, shouldRemind(about: update) { showUpdateWindow() }
        reportFailedUpdate()
        Task {
            await checkForUpdatesIfDue()
            scheduleUpdateCheck()
        }
    }

    /// Through the system scheduler: macOS picks a convenient moment.
    private func scheduleUpdateCheck() {
        updateScheduler?.invalidate()
        updateScheduler = nil
        guard checkUpdates else { return }
        // Still due after a check: there was no connection, so try again in an hour.
        let wait = untilNextUpdateCheck()
        let scheduler = NSBackgroundActivityScheduler(identifier: "com.daniil.screenshelf.updatecheck")
        scheduler.repeats = false
        scheduler.interval = wait > 0 ? max(60, wait) : 60 * 60
        scheduler.tolerance = scheduler.interval / 20
        scheduler.qualityOfService = .utility
        scheduler.schedule { completion in
            Task { @MainActor in
                await AppState.shared.checkForUpdatesIfDue()
                completion(.finished)
                AppState.shared.scheduleUpdateCheck()
            }
        }
        updateScheduler = scheduler
    }

    private func untilNextUpdateCheck(now: Date = Date()) -> TimeInterval {
        // 2.14.2 and earlier have not saved how the last check ended.
        guard lastGoodCheck != nil || checkError != nil else { return 0 }
        return Updater.untilNextCheck(last: UserDefaults.standard.object(forKey: UpdateKeys.lastCheck) as? Date, now: now)
    }

    func checkForUpdatesIfDue(now: Date = Date()) async {
        guard untilNextUpdateCheck(now: now) == 0 else { return }
        await checkForUpdates(now: now)
    }

    /// The update found earlier stays in the menu after a relaunch, without asking GitHub again.
    func restoreFoundUpdate(currentVersion: String = Updater.currentVersion) {
        lastGoodCheck = UserDefaults.standard.object(forKey: UpdateKeys.lastGood) as? Date
        checkError = UserDefaults.standard.string(forKey: UpdateKeys.checkError).flatMap(Updater.CheckError.init)
        availableUpdate = UserDefaults.standard.data(forKey: UpdateKeys.found)
            .flatMap { try? JSONDecoder().decode(AvailableUpdate.self, from: $0) }
            .flatMap { Updater.isNewer($0.version, than: currentVersion) ? $0 : nil }
    }

    /// Tests answer instead of GitHub.
    @ObservationIgnored var fetchLatest: () async throws -> AvailableUpdate? = { try await Updater.checkLatest() }

    /// manual: the user clicked "Check". alertIfNone: answer with an alert, because the menu is closed by then.
    func checkForUpdates(manual: Bool = false, alertIfNone: Bool = false, now: Date = Date()) async {
        guard !checkingUpdate else { return }
        checkingUpdate = true
        let answer: Result<AvailableUpdate?, Error>
        do { answer = .success(try await fetchLatest()) } catch { answer = .failure(error) }
        checkingUpdate = false
        let defaults = UserDefaults.standard
        switch answer {
        case let .success(update):
            defaults.set(now, forKey: UpdateKeys.lastCheck)
            defaults.set(now, forKey: UpdateKeys.lastGood)
            defaults.removeObject(forKey: UpdateKeys.checkError)
            defaults.set(try? JSONEncoder().encode(update), forKey: UpdateKeys.found)
            lastGoodCheck = now
            checkError = nil
            availableUpdate = update
            if let update, manual || shouldRemind(about: update) { showUpdateWindow() }
        case let .failure(error):
            DebugLog.write("update check failed: \(error)")
            let error = error as? Updater.CheckError ?? .network
            // Without a connection nothing was asked, so the check of the day is still ahead.
            if error == .badResponse { defaults.set(now, forKey: UpdateKeys.lastCheck) }
            defaults.set(error.rawValue, forKey: UpdateKeys.checkError)
            checkError = error
        }
        guard alertIfNone, availableUpdate == nil else { return }
        showUpdateAlert(updateStatus(now: now).text(version: currentVersion).text,
                        checkError == nil ? "" : tr("Проверь интернет и попробуй ещё раз.", "Check your connection and try again."))
    }

    /// Show the window on our own only if the user hasn't skipped this version or asked to be reminded later.
    private func shouldRemind(about update: AvailableUpdate) -> Bool {
        let d = UserDefaults.standard
        if d.string(forKey: UpdateKeys.skipped) == update.version { return false }
        if let until = d.object(forKey: UpdateKeys.remindAfter) as? Date, until > Date() { return false }
        return true
    }

    /// The "ScreenShelf X is available" window: release notes and buttons.
    func showUpdateWindow() {
        // A developer build is rebuilt from the project, see the Developer menu.
        guard availableUpdate != nil, !isDeveloperBuild else { return }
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

    /// "Remind Me Later": show it again in about a day.
    func remindLater() {
        postponeUpdateReminder()
        WindowManager.shared.close(id: "update")
    }

    /// "Skip": stop offering this version (it stays visible in the menu).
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
        guard let update = availableUpdate, !installingUpdate, !isDeveloperBuild else { return }
        installingUpdate = true
        updateInstallError = nil
        DebugLog.write("update \(update.version): installing")
        Task {
            do {
                // Before the download, and once more after it: the script that replaces the app doesn't wait for answers.
                guard await settleEdits() else {
                    installingUpdate = false
                    return
                }
                let ready = try await Updater.prepare(update)
                guard await settleEdits() else {
                    Updater.discard(ready)
                    installingUpdate = false
                    return
                }
                UserDefaults.standard.set(update.version, forKey: UpdateKeys.installing)
                // This app is gone when the update goes well. If it is still here, it could not quit.
                try Updater.startSwap(ready) { _ in Task { @MainActor in AppState.shared.updateCancelled() } }
                DebugLog.write("update \(update.version): handed off, quitting")
                NSApplication.shared.terminate(nil)
            } catch {
                DebugLog.write("update \(update.version) failed: \(error)")
                UserDefaults.standard.removeObject(forKey: UpdateKeys.installing)
                installingUpdate = false
                updateInstallError = (error as? PhraseError)?.phrase
                    ?? Phrase("Не удалось обновиться — попробуй позже.", "Couldn’t update. Try again later.")
            }
        }
    }

    /// ScreenShelf didn't quit in time, so nothing was replaced.
    func updateCancelled() {
        DebugLog.write("update cancelled: the app is still running")
        UserDefaults.standard.removeObject(forKey: UpdateKeys.installing)
        installingUpdate = false
        showUpdateError(.notClosed)
    }

    /// At launch: the app quit for an update, but this is the old version again.
    func reportFailedUpdate(currentVersion: String = Updater.currentVersion) {
        guard let version = UserDefaults.standard.string(forKey: UpdateKeys.installing) else { return }
        UserDefaults.standard.removeObject(forKey: UpdateKeys.installing)
        if Updater.isNewer(version, than: currentVersion) { showUpdateError(.notInstalled) }
    }

    private func showUpdateError(_ error: Updater.UpdateError) {
        if AppProfile.hasInterface { showUpdateWindow() }
        updateInstallError = error.phrase
    }

    private func showUpdateAlert(_ title: String, _ text: String) {
        DispatchQueue.main.async {
            NSApp.comeForward()
            let alert = NSAlert()
            alert.messageText = title
            alert.informativeText = text
            alert.addButton(withTitle: "OK")
            alert.runModal()
        }
    }

    // MARK: Welcome

    func showWelcome() {
        WindowManager.shared.show(
            id: "welcome",
            title: nil,
            size: WelcomeView.size,
            onClose: { AppState.shared.welcomeClosed() }
        ) {
            WelcomeView().environment(self)
        }
    }

    enum WelcomeStep: Int, CaseIterable {
        case hello, setup, firstShot
    }

    var welcomeStep: WelcomeStep = .hello
    /// The first screenshot taken while the welcome window is open.
    var welcomeShot: HistoryItem?

    /// The main button of the welcome window.
    func continueWelcome() {
        switch welcomeStep {
        case .hello:
            welcomeStep = .setup
        case .setup:
            finishSetup()
            welcomeStep = .firstShot
        case .firstShot:
            WindowManager.shared.close(id: "welcome")
        }
    }

    /// Closing the window early is fine too: ScreenShelf starts with the folder macOS already uses.
    func welcomeClosed() {
        finishSetup()
        welcomeStep = .hello
        welcomeShot = nil
        shelf.show()
    }

    /// Starts watching the folder. macOS asks for access here, right after the user has read why.
    private func finishSetup() {
        guard !UserDefaults.standard.bool(forKey: Self.welcomeKey) else { return }
        UserDefaults.standard.set(true, forKey: Self.welcomeKey)
        if let folder = welcomeFolder {
            welcomeFolder = nil
            useFolder(folder)
        } else {
            startWatching()
        }
    }

    // MARK: Screenshot folder

    /// Re-reads where macOS saves screenshots and starts watching. macOS may ask for access here,
    /// so the check runs in the background and the interface doesn't freeze.
    func startWatching() {
        let settings = ScreencaptureSettings.current()
        captureSettings = settings
        watchedFolder = AppProfile.testScreenshots ?? settings.screenshots
        DebugLog.write("watch folders: \(settings.folders.map(\.path)), files: \(settings.savesFiles)")

        if queue == nil {
            queue = ProcessingQueue { [weak self] job in
                await self?.handle(job)
            }
        }

        folderCheck?.cancel()
        folderCheck = Task {
            let results = await Task.detached {
                settings.folders.map { (url: $0, problem: FolderProblem.check($0)) }
            }.value
            guard !Task.isCancelled else { return }
            watchers.forEach { $0.stop() }
            watchers = results.filter { $0.problem == nil }.map { makeWatcher($0.url) }
            let started = watchers.map { $0.start() }
            let problem = results.compactMap(\.problem).first
                ?? (started.contains(false) ? .denied(settings.screenshots) : nil)
                ?? (settings.savesFiles ? nil : .notSavedAsFiles)
            DebugLog.write("watchers started: \(started), problem: \(String(describing: problem))")
            startArchiveChecks()
            report(problem)
        }
    }

    private func makeWatcher(_ folder: URL) -> InboxWatcher {
        InboxWatcher(
            url: folder,
            isKnown: { [weak self] url in
                let path = url.standardizedFileURL.path
                return self?.history.contains { $0.currentURL.standardizedFileURL.path == path } ?? false
            },
            onNewFiles: { [weak self] urls in self?.enqueue(AppProfile.copiesForTesting(of: urls)) },
            onMissing: { [weak self] in self?.refreshFolder(force: true) },
            onChange: { [weak self] in self?.followFiles() }
        )
    }

    /// Shows the help window once per problem and closes it when the problem is gone.
    private func report(_ problem: FolderProblem?) {
        let old = folderProblem
        guard problem != old else { return }
        folderProblem = problem
        switch problem {
        case nil:
            WindowManager.shared.close(id: "folder")
        case .notSavedAsFiles:
            // It may be a deliberate choice, so mention it once and then only in the menu.
            if !UserDefaults.standard.bool(forKey: "didExplainClipboard") {
                UserDefaults.standard.set(true, forKey: "didExplainClipboard")
                showFolderHelp()
            }
        default:
            showFolderHelp()
        }
    }

    /// Follows the folder without restarts: settings changed in ⌘⇧5, a drive was connected,
    /// or the user came back from System Settings after allowing access.
    private func observeFolderChanges() {
        captureObserver = ScreencaptureObserver {
            Task { @MainActor in AppState.shared.refreshFolder() }
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didActivateApplicationNotification] {
            center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated {
                    guard AppState.shared.folderProblem != nil else { return }
                    AppState.shared.refreshFolder(force: true)
                }
            }
        }
    }

    /// macOS changes several settings at once, so wait a moment and read them together.
    private func refreshFolder(force: Bool = false) {
        guard UserDefaults.standard.bool(forKey: Self.welcomeKey) else { return }
        folderRefresh?.cancel()
        folderRefresh = Task {
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled else { return }
            if force || ScreencaptureSettings.current() != captureSettings {
                startWatching()
            }
        }
    }

    func showFolderHelp() {
        WindowManager.shared.show(id: "folder", title: nil, size: CGSize(width: 420, height: 330)) {
            FolderHelpView().environment(self)
        }
    }

    /// Asks for a folder. Creating a new one right in the panel works too.
    func pickFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = watchedFolder
        panel.message = tr("Куда macOS будет сохранять скрины и записи экрана?", "Where should macOS save screenshots and recordings?")
        panel.prompt = tr("Выбрать", "Choose")
        NSApp.comeForward()
        return panel.runModal() == .OK ? panel.url : nil
    }

    func chooseFolder() {
        if let folder = pickFolder() { useFolder(folder) }
    }

    /// Switches macOS to this folder, creating it if needed. Existing screenshots stay where they are.
    func useFolder(_ folder: URL) {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: folder, withIntermediateDirectories: true)
            guard fm.isWritableFile(atPath: folder.path) else { throw CocoaError(.fileWriteNoPermission) }
        } catch {
            showUpdateAlert(
                tr("В эту папку нельзя сохранять скрины", "Screenshots can’t be saved to this folder"),
                error.localizedDescription
            )
            startWatching()
            return
        }
        ScreencaptureSettings.save(to: folder)
        startWatching()
    }

    func saveScreenshotsAsFiles() {
        ScreencaptureSettings.saveAsFiles()
        startWatching()
    }

    func openFolderPrivacySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_FilesAndFolders") {
            NSWorkspace.shared.open(url)
        }
    }

    private func enqueue(_ urls: [URL]) {
        let app = FrontAppTracker.shared.current
        DebugLog.write("enqueue \(urls.count), app: \(app?.short ?? "nil")")
        // Before the shelf appears: the windows should be as they are in the picture.
        let windows = ScreenWindow.current(includingOwn: !hideFromCapture)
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
            queue?.enqueue(Job(url: url, app: app, placeholderID: placeholder.id, windows: windows))
        }
        quietNow = quietInFullScreen && FullScreenDetector.isFullScreen(bundleID: app?.bundleID)
        if quietNow {
            DebugLog.write("quiet: full-screen app, shelf stays hidden")
        }
        // The shelf pops up immediately, without waiting for processing.
        if !pausePopup && !quietNow {
            shelf.show()
        }
        shelf.relayoutSoon()
    }

    func handle(_ job: Job) async {
        let result = await Processor.process(job)
        pending.removeAll { $0.id == job.placeholderID }
        guard var item = result else {
            shelf.relayoutSoon()
            DebugLog.write("processor returned nil (file gone)")
            return
        }
        DebugLog.write("done, failed: \(item.failed)")
        hasNewScreens = true
        // The same card on the shelf gets its name in place instead of being swapped for another one.
        item.id = job.placeholderID
        if welcomeStep == .firstShot, !item.failed { welcomeShot = item }
        history.insert(item, at: 0)
        history = HistoryStore.trimmed(history)
        saveHistory()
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

    // MARK: Actions

    /// What the shelf shows now: the regular list or search results from the whole history.
    var visibleShelfItems: [HistoryItem] {
        let query = shelf.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard shelf.searching, !query.isEmpty else { return shelfItems }
        let found = history.filter { matches($0, query: query) }
        return Array((found.filter(\.isPinned) + found.filter { !$0.isPinned }).prefix(Self.searchLimit))
    }

    /// The shelf shows the best matches, History shows all of them.
    static let searchLimit = 50

    /// Search by file name, app and recognized text (ignores case and the Russian ё/е difference).
    /// Every word must be there, in any order: "safari checkout".
    func matches(_ item: HistoryItem, query: String) -> Bool {
        let app = item.app.map(AppNames.title) ?? ""
        return query.split(whereSeparator: \.isWhitespace).allSatisfy { word in
            item.displayName.localizedStandardContains(word)
                || app.localizedStandardContains(word)
                || (item.app?.localizedStandardContains(word) ?? false)
                || (item.searchText?.localizedStandardContains(word) ?? false)
        }
    }

    /// The History window: all screenshots in a grid.
    func showHistory() {
        followFiles()
        WindowManager.shared.show(
            id: "history",
            title: Phrase("История", "History"),
            size: CGSize(width: 1060, height: 680),
            resizable: true,
            toolbar: true,
            onKey: { HistoryBrowser.shared.handleKey($0) },
            onClose: { HistoryBrowser.shared.reset() }
        ) {
            HistoryView().environment(self)
        }
    }

    /// Finished screenshots on the shelf (not in progress, no errors).
    var readyShelfItems: [HistoryItem] {
        visibleShelfItems.filter { !$0.failed && !isPending($0) }
    }

    var selectedItems: [HistoryItem] {
        readyShelfItems.filter { shelf.selection.contains($0.id) }
    }

    /// What to drag with a card: the whole selection if the card is part of it.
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
        let pasteboard = AppProfile.pasteboard
        pasteboard.clearContents()
        pasteboard.writeObjects(items.map { $0.currentURL as NSURL })
    }

    func share(_ items: [HistoryItem], from view: NSView? = nil) {
        guard !items.isEmpty, let anchor = view ?? shelf.anchorView else { return }
        let picker = NSSharingServicePicker(items: items.map(\.currentURL))
        let x = view == nil ? 20 : anchor.bounds.midX
        picker.show(relativeTo: NSRect(x: x, y: 20, width: 1, height: 1), of: anchor, preferredEdge: .maxY)
    }

    func openRoot() {
        NSWorkspace.shared.open(watchedFolder)
    }

    func reveal(_ item: HistoryItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.currentURL])
    }

    func copy(_ item: HistoryItem) {
        let pasteboard = AppProfile.pasteboard
        pasteboard.clearContents()
        // A GIF as a picture would be one still frame.
        if item.isEditable, !item.hasManyFrames, let image = NSImage(contentsOf: item.currentURL) {
            pasteboard.writeObjects([image])
        } else {
            pasteboard.writeObjects([item.currentURL as NSURL])
        }
    }

    /// Styled screenshot: background, rounded corners and shadow. The new file goes to the shelf and the clipboard.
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
            saveHistory()
            copy(made)
            shelf.show()
            shelf.relayoutSoon()
        }
    }

    // MARK: Editor

    private func editorID(_ id: UUID) -> String { "editor-\(id.uuidString)" }

    func openEditor(_ item: HistoryItem) {
        guard !item.isVideo, !item.failed else { return }
        guard !item.hasManyFrames else {
            shelf.showToast(item.isGIF ? HistoryItem.gifNote : HistoryItem.framesNote, symbol: "exclamationmark.circle")
            return
        }
        let current = history.first { $0.id == item.id } ?? item
        guard let model = openEditors[current.id] ?? EditorModel(item: current) else {
            Log.files.error("Editor: cannot load image")
            return
        }
        openEditors[current.id] = model
        shelf.hold(editorID(current.id))

        // Fit the window to the screenshot, up to 85% of the screen.
        let screen = NSScreen.main?.visibleFrame.size ?? CGSize(width: 1440, height: 900)
        let chrome = CGSize(width: 56, height: 190)
        let factor = min(
            1,
            (screen.width * 0.85 - chrome.width) / model.pointSize.width,
            (screen.height * 0.85 - chrome.height) / model.pointSize.height
        )
        let size = CGSize(
            width: max(EditorView.minSize.width, model.pointSize.width * factor + chrome.width),
            height: max(EditorView.minSize.height, model.pointSize.height * factor + chrome.height)
        )

        WindowManager.shared.show(
            id: editorID(current.id),
            title: Phrase(verbatim: current.displayName),
            size: size,
            resizable: true,
            shouldClose: { AppState.shared.confirmCloseEditor(model) },
            onKey: { model.handleToolKey($0) },
            onClose: {
                model.stop()
                AppState.shared.openEditors[model.item.id] = nil
                AppState.shared.shelf.release(AppState.shared.editorID(model.item.id))
            }
        ) {
            EditorView(model: model).environment(self)
        }
    }

    func closeEditor(_ model: EditorModel) {
        model.stop()
        openEditors[model.item.id] = nil
        WindowManager.shared.close(id: editorID(model.item.id))
    }

    /// "Cancel" in the editor: ask first if there are edits.
    func cancelEditing(_ model: EditorModel) {
        WindowManager.shared.requestClose(id: editorID(model.item.id))
    }

    /// true means the window can close. With unsaved edits, show a question and keep it open for now.
    /// A search for private info doesn't hold the window: it stops together with it.
    func confirmCloseEditor(_ model: EditorModel) -> Bool {
        // While saving, the window stays: it closes by itself, or shows what went wrong.
        guard !model.saving else { return false }
        model.cancelFinishing()
        guard model.hasUnsavedWork,
              let window = WindowManager.shared.window(id: editorID(model.item.id)) else { return true }
        guard window.attachedSheet == nil else { return false }
        Task {
            switch await askAboutEdits(model) {
            case .save: finishEditing(model)
            case .discard: closeEditor(model)
            case .cancel: break
            }
        }
        return false
    }

    enum EditsAnswer { case save, discard, cancel }

    /// "Save your changes?" on the editor window. Tests answer instead of the user.
    @ObservationIgnored lazy var askAboutEdits: (EditorModel) async -> EditsAnswer = { [unowned self] in
        await showEditsQuestion($0)
    }

    private func showEditsQuestion(_ model: EditorModel) async -> EditsAnswer {
        guard let window = WindowManager.shared.window(id: editorID(model.item.id)) else { return .cancel }
        let alert = NSAlert()
        alert.messageText = tr("Сохранить правки?", "Save your changes?")
        alert.informativeText = tr(
            "Если не сохранить, всё, что ты добавил на скрин, пропадёт.",
            "If you don’t save, everything you added to the screenshot will be lost."
        )
        alert.addButton(withTitle: tr("Сохранить", "Save"))
        alert.addButton(withTitle: tr("Отмена", "Cancel")).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: tr("Не сохранять", "Don’t Save")).hasDestructiveAction = true
        switch await alert.beginSheetModal(for: window) {
        case .alertFirstButtonReturn: return .save
        case .alertThirdButtonReturn: return .discard
        default: return .cancel
        }
    }

    // MARK: Unsaved edits before quitting

    /// Editors on the screen, by screenshot.
    @ObservationIgnored var openEditors: [UUID: EditorModel] = [:]
    @ObservationIgnored private var settlingEdits = false

    var hasUnsettledEdits: Bool {
        openEditors.values.contains(where: isUnsettled)
    }

    private func isUnsettled(_ model: EditorModel) -> Bool {
        model.saving || model.isFinishing || model.findingPrivate || model.hasUnsavedWork
    }

    /// Asks about every editor with unsaved edits. false: the app must keep running,
    /// because the user cancelled or something could not be saved.
    func settleEdits() async -> Bool {
        guard !settlingEdits else { return false }
        settlingEdits = true
        defer { settlingEdits = false }
        while let model = openEditors.values.first(where: isUnsettled) {
            if let finishing = model.finishing {
                await finishing.value
                // The editor is still open: it shows why nothing was saved.
                if openEditors[model.item.id] === model { return false }
                continue
            }
            if model.findingPrivate {
                guard await model.finishPrivateSearch() || openEditors[model.item.id] == nil else { return false }
                continue
            }
            if model.saving {
                try? await Task.sleep(for: .milliseconds(50))
                continue
            }
            if let window = WindowManager.shared.window(id: editorID(model.item.id)) {
                WindowManager.shared.show(window)
                // The same question may be there already, after the red button.
                if let sheet = window.attachedSheet { window.endSheet(sheet, returnCode: .cancel) }
            }
            switch await askAboutEdits(model) {
            case .cancel:
                return false
            case .discard:
                closeEditor(model)
            case .save:
                switch await saveEdits(model) {
                case .unchanged, .saved: closeEditor(model)
                case .needsReview, .failed: return false
                }
            }
        }
        return true
    }

    /// Quit from the menu, from macOS or for an update. With unsaved edits, asks first and then quits again.
    func shouldQuit() -> Bool {
        guard hasUnsettledEdits else { return true }
        Task {
            if await settleEdits() { NSApplication.shared.terminate(nil) }
        }
        return false
    }

    /// Saves what the editor shows over the screenshot (the original goes to a backup),
    /// remembers the edits so they can be changed later, and copies the result to the clipboard.
    func finishEditing(_ model: EditorModel) {
        model.finish { [self] in
            switch await saveEdits(model) {
            case .unchanged:
                closeEditor(model)
            case let .saved(item):
                closeEditor(model)
                await refreshThumbnail(item)
                copy(item)
                shelf.show()
            case .needsReview, .failed:
                break
            }
        }
    }

    enum EditResult {
        case unchanged
        /// The screenshot, or the copy next to it.
        case saved(HistoryItem)
        /// The file changed under the editor: the edits are on its new version now, not saved yet.
        case needsReview
        case failed
    }

    /// Never writes over a version of the file that the editor has not shown.
    func saveEdits(_ model: EditorModel) async -> EditResult {
        guard await model.finishPrivateSearch() else { return .failed }
        model.prepareForSave()
        guard model.dirty else { return .unchanged }
        model.saving = true
        defer { model.saving = false }
        model.errorText = nil
        model.note = nil
        let current = history.first { $0.id == model.item.id } ?? model.item
        let url = current.currentURL
        let document = model.document
        let source = model.source
        let input = Unchecked(value: (model.base, model.properties))
        let unit = model.unit
        do {
            try await Task.detached(priority: .userInitiated) {
                let (base, properties) = input.value
                guard let image = EditorRenderer.render(base: base, document: document, unit: unit)
                else { throw EditorRenderer.Failure.write }
                try EditBackup.save(image, document: document, id: current.id, over: url,
                                    source: source, properties: properties)
            }.value
            model.dirty = false
            let saved = matchExtension(current)
            let name = cleanName(of: saved, from: model.hiddenTexts)
            pictureChanged(name.item)
            if saved.currentURL.pathExtension != url.pathExtension {
                shelf.showToast(Phrase("Сохранён как PNG: macOS не умеет записывать WebP", "Saved as PNG: macOS can’t write WebP"), symbol: "doc")
            }
            if name.change == .failed {
                shelf.showToast(Phrase("Скрин сохранён, но личное осталось в имени файла", "Saved, but private info is still in the file name"),
                                symbol: "exclamationmark.triangle")
            }
            return .saved(name.item)
        } catch EditBackup.Failure.changedOutside {
            if let new = EditBackup.source(current.id, url), model.adopt(new) {
                model.errorText = Phrase(
                    "Скрин изменился, пока был открыт редактор. Твои правки перенесены на новую версию — проверь и сохрани ещё раз",
                    "The screenshot changed while the editor was open. Your edits are now on the new version. Check them and save again"
                )
                return .needsReview
            }
            if FileManager.default.fileExists(atPath: url.path), let copy = await saveNextTo(current, model) {
                model.dirty = false
                shelf.showToast(Phrase("Скрин изменился в другой программе — твои правки сохранены рядом, в копии",
                                       "The screenshot changed in another app — your edits are in a copy next to it"),
                                symbol: "doc.on.doc")
                return .saved(copy)
            }
        } catch {
            Log.files.error("Edit failed: \(Log.code(error), privacy: .public)")
        }
        model.errorText = Phrase("Не получилось сохранить — скрин не изменён",
                                 "Couldn’t save — screenshot unchanged")
        return .failed
    }

    /// The edits don't fit the new version of the file, so both versions stay.
    private func saveNextTo(_ item: HistoryItem, _ model: EditorModel) async -> HistoryItem? {
        let document = model.document
        let input = Unchecked(value: (model.base, model.properties))
        let unit = model.unit
        let url = item.currentURL
        let encoded = await Task.detached(priority: .userInitiated) { () -> URL? in
            let (base, properties) = input.value
            guard let image = EditorRenderer.render(base: base, document: document, unit: unit) else { return nil }
            return try? EditorRenderer.encode(image, nextTo: url, sourceProperties: properties)
        }.value
        guard let encoded else { return nil }
        let destination = FileOrganizer.uniqueURL(
            in: url.deletingLastPathComponent(), base: item.baseName + tr("-правки", "-edited"), ext: encoded.pathExtension
        )
        do {
            try FileManager.default.moveItem(at: encoded, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: encoded)
            return nil
        }
        // In the history at once, so the folder watcher doesn't take it for a new screenshot.
        let made = HistoryItem(
            originalName: destination.lastPathComponent, currentURL: destination, category: item.category,
            app: item.app, date: Date(), isVideo: false, duration: nil
        )
        history.insert(made, at: 0)
        history = HistoryStore.trimmed(history)
        saveHistory()
        updateSearchText(made)
        return made
    }

    func hasEditBackup(_ item: HistoryItem) -> Bool {
        EditBackup.exists(item.id)
    }

    /// Tests answer instead of the user.
    @ObservationIgnored lazy var confirmRevert: (HistoryItem) -> Bool = { [unowned self] in askToRevert($0) }

    func restoreEdit(_ item: HistoryItem) {
        let url = item.currentURL
        let fingerprint = EditBackup.fingerprint(url)
        if EditBackup.isChangedOutside(item.id, url), !confirmRevert(item) { return }
        do {
            try EditBackup.restore(item.id, to: url, expecting: fingerprint)
            pictureChanged(matchExtension(item))
        } catch {
            Log.files.error("Restore failed: \(Log.code(error), privacy: .public)")
            shelf.showToast(Phrase("Не получилось вернуть — скрин не изменён", "Couldn’t revert — screenshot unchanged"),
                            symbol: "exclamationmark.triangle")
        }
    }

    private func askToRevert(_ item: HistoryItem) -> Bool {
        shelf.hold("dialog")
        defer { shelf.release("dialog") }
        NSApp.comeForward()
        let alert = NSAlert()
        alert.messageText = tr("Вернуть первый оригинал?", "Revert to the first original?")
        alert.informativeText = tr(
            "Скрин изменён в другой программе. Если вернуть оригинал, эти изменения пропадут.",
            "This screenshot was changed in another app. Those changes will be lost if you revert."
        )
        alert.addButton(withTitle: tr("Отмена", "Cancel")).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: tr("Вернуть", "Revert")).hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }

    func refreshThumbnail(_ item: HistoryItem) async {
        let key = PictureKey(item)
        // A picture that has changed meanwhile must not come back.
        if let image = await Thumbnailer.thumbnail(for: item), key == PictureKey(item) {
            shelf.thumbnails[item.id] = image
        }
    }

    /// How many times the picture in the file was replaced since launch. The file keeps its name, so previews
    /// need this to notice (see PictureKey).
    private(set) var pictureVersions: [UUID: Int] = [:]

    /// The file has a new picture: edited, hidden or reverted. Everything that shows it is updated.
    func pictureChanged(_ item: HistoryItem) {
        pictureVersions[item.id, default: 0] += 1
        followFiles()
        FloatingShotController.shared.refresh(item)
        Task { await refreshThumbnail(item) }
        updateSearchText(item)
    }

    @ObservationIgnored private var textUpdates: [UUID: Task<Void, Never>] = [:]

    /// The old text goes away at once: it may have what is hidden now. If the new picture can't be read,
    /// the screenshot is found only by its name.
    private func updateSearchText(_ item: HistoryItem) {
        func set(_ text: String?) {
            guard let index = history.firstIndex(where: { $0.id == item.id }), history[index].searchText != text else { return }
            history[index].searchText = text
            saveHistory()
        }
        set(nil)
        textUpdates[item.id]?.cancel()
        textUpdates[item.id] = Task {
            let lines = await OCRService.recognize(url: item.currentURL)
            // The picture has changed again: its own update is on the way.
            guard !Task.isCancelled else { return }
            textUpdates[item.id] = nil
            set(Processor.searchable(lines.map(\.text).joined(separator: "\n")))
        }
    }

    func rename(_ item: HistoryItem, to raw: String) {
        var base = Namer.cleanManual(raw)
        // Typed with the extension, as in Finder.
        let ext = "." + item.currentURL.pathExtension
        if ext.count > 1, base.lowercased().hasSuffix(ext.lowercased()) { base.removeLast(ext.count) }
        guard !base.isEmpty, base != item.baseName else { return }
        perform(item) { try FileOrganizer.rename(item.currentURL, toBase: base) }
    }

    func restoreOriginalName(_ item: HistoryItem) {
        guard item.isRenamed else { return }
        perform(item) { try FileOrganizer.rename(item.currentURL, toBase: item.originalBase) }
    }

    /// Tests make it fail.
    @ObservationIgnored var renameFile: (URL, String) throws -> URL = { try FileOrganizer.rename($0, toBase: $1) }

    /// Returns the new place. Tests use a folder of their own instead of the real Trash.
    @ObservationIgnored var moveToTrash: (URL) throws -> URL? = { file in
        var resulting: NSURL?
        try FileManager.default.trashItem(at: file, resultingItemURL: &resulting)
        return resulting as URL?
    }

    func trash(_ item: HistoryItem) { trash([item]) }

    /// Moves files to the Trash. One Undo brings all of them back.
    func trash(_ items: [HistoryItem]) {
        guard !items.isEmpty else { return }
        // Under the names they have now.
        followFiles()
        let items = items.map { item in history.first { $0.id == item.id } ?? item }
        // The next card slides under the cursor, so show its buttons right away.
        if let hovered = shelf.hoveringID, items.contains(where: { $0.id == hovered }) {
            let visible = visibleShelfItems
            let index = visible.firstIndex { $0.id == hovered }
            shelf.hoveringID = index.flatMap { visible.indices.contains($0 + 1) ? visible[$0 + 1].id : nil }
        }
        var trashed: [(item: HistoryItem, trashURL: URL)] = []
        var removed = Set<UUID>()
        var failed = false
        for item in items {
            // The file is already gone, just remove the record. It may have been moved, so its original stays.
            guard FileManager.default.fileExists(atPath: item.currentURL.path) else {
                removed.insert(item.id)
                continue
            }
            do {
                let inTrash = try moveToTrash(item.currentURL)
                removed.insert(item.id)
                if let inTrash { trashed.append((item, inTrash)) }
            } catch {
                Log.files.error("Trash failed: \(Log.code(error), privacy: .public)")
                failed = true
            }
        }
        history.removeAll { removed.contains($0.id) }
        shelf.selection.subtract(removed)
        saveHistory()
        shelf.relayoutSoon()
        if !trashed.isEmpty {
            // Undo is possible only for the last deletion, so the originals of earlier ones are erased now.
            checkOriginals(erase: .queued)
            let now = clock()
            trashed.forEach { EditBackup.remember($0.item.id, at: $0.trashURL, deletedAt: now) }
            lastTrashed = trashed
            lastTrashedAt = now
        }
        if failed {
            shelf.showToast(Phrase("Не получилось удалить — файл на месте", "Couldn’t delete — the file is still there"), symbol: "exclamationmark.triangle")
        } else if let first = trashed.first {
            let count = Phrase.screenshots(trashed.count)
            let text = trashed.count == 1
                ? Phrase("В корзине: \(first.item.title)", "Moved to Trash: \(first.item.title)")
                : Phrase("В корзине: \(count.ru)", "Moved to Trash: \(count.en)")
            shelf.showToast(text, symbol: "trash", actionTitle: Phrase("Вернуть", "Undo")) { AppState.shared.undoTrash() }
        }
    }

    // MARK: Originals of deleted screenshots

    /// Originals whose screenshot can't be found. Settings show how many there are.
    var lostOriginals: Set<UUID> = []
    @ObservationIgnored private var originalsScheduler: NSBackgroundActivityScheduler?

    func checkOriginals(erase: EditBackup.Erase = .overdue) {
        let lost = EditBackup.sweep(history: history, erase: erase, now: clock())
        if lost != lostOriginals { lostOriginals = lost }
    }

    /// Finishes what the last session has left, then looks for deleted screenshots once an hour (no timers).
    private func startOriginalChecks() {
        EditBackup.removeUnfinishedCopies()
        checkOriginals(erase: .queued)
        let scheduler = NSBackgroundActivityScheduler(identifier: "com.daniil.screenshelf.originals")
        scheduler.repeats = true
        scheduler.interval = 60 * 60
        scheduler.tolerance = 15 * 60
        scheduler.qualityOfService = .utility
        scheduler.schedule { completion in
            Task { @MainActor in
                AppState.shared.checkOriginals()
                completion(.finished)
            }
        }
        originalsScheduler = scheduler
    }

    /// Tests answer instead of the user.
    @ObservationIgnored lazy var confirmDeleteOriginals: (Int) -> Bool = { [unowned self] in askToDeleteOriginals($0) }

    func deleteLostOriginals() {
        checkOriginals()
        let shown = lostOriginals
        guard !shown.isEmpty, confirmDeleteOriginals(shown.count) else { return }
        // A drive may have been connected during the question.
        checkOriginals()
        lostOriginals.intersection(shown).forEach(EditBackup.remove)
        checkOriginals()
    }

    private func askToDeleteOriginals(_ count: Int) -> Bool {
        NSApp.comeForward()
        let alert = NSAlert()
        alert.messageText = tr("Удалить оригиналы без скрина (\(count))?", "Delete originals without a screenshot (\(count))?")
        alert.informativeText = tr(
            "Если такой скрин найдётся, снять с него размытие или вернуть его как было до правок уже не получится.",
            "If you find such a screenshot later, you won’t be able to remove its blur or revert its edits."
        )
        alert.addButton(withTitle: tr("Отмена", "Cancel")).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: tr("Удалить", "Delete")).hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }

    // MARK: Archive

    @ObservationIgnored private var archiveScheduler: NSBackgroundActivityScheduler?

    /// The archive folder lives inside the screenshot folder.
    var archiveFolder: URL {
        FileOrganizer.archiveFolder(in: watchedFolder, language: language)
    }

    /// Runs at launch and then a few times a day through the system scheduler (no timers).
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

    /// Moves unpinned screenshots older than the limit to the archive. Never deletes anything.
    /// Only touches files directly inside the screenshot folder, not ones the user has moved.
    func archiveOldScreens() {
        guard archiveAfterDays > 0 else { return }
        let cutoff = Date().addingTimeInterval(-Double(archiveAfterDays) * 24 * 60 * 60)
        let roots = Set((captureSettings?.folders ?? [watchedFolder]).map(\.standardizedFileURL.path))
        let fm = FileManager.default
        var moved = 0
        for index in history.indices {
            let item = history[index]
            guard !item.isPinned, !item.failed, item.date < cutoff,
                  roots.contains(item.currentURL.deletingLastPathComponent().standardizedFileURL.path),
                  fm.fileExists(atPath: item.currentURL.path)
            else { continue }
            do {
                let url = try FileOrganizer.move(item.currentURL, toDir: archiveFolder, base: item.baseName)
                history[index].currentURL = url
                EditBackup.remember(item.id, at: url)
                moved += 1
            } catch {
                Log.files.error("Archive failed: \(Log.code(error), privacy: .public)")
            }
        }
        guard moved > 0 else { return }
        saveHistory()
        DebugLog.write("archived \(moved) old screens")
    }

    func openArchive() {
        try? FileManager.default.createDirectory(at: archiveFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.open(archiveFolder)
    }

    // MARK: Shelf actions

    @ObservationIgnored private var lastTrashed: [(item: HistoryItem, trashURL: URL)] = []
    @ObservationIgnored private var lastTrashedAt = Date.distantPast
    /// Tests move the time.
    @ObservationIgnored var clock: () -> Date = { Date() }

    /// "Undo" after a delete: moves the files from the Trash back to their places and to the shelf.
    /// Works as long as the originals are kept, so a screenshot never comes back without its original.
    func undoTrash() {
        let batch = lastTrashed
        guard !batch.isEmpty else { return }
        lastTrashed = []
        guard clock().timeIntervalSince(lastTrashedAt) < EditBackup.keepDeletedFor else {
            shelf.showToast(Phrase("Прошло больше суток — скрин ищи в Корзине", "More than a day has passed — look in the Trash"), symbol: "trash")
            return
        }
        var failed = false
        for (item, trashURL) in batch {
            let original = item.currentURL
            let destination = FileOrganizer.uniqueURL(
                in: original.deletingLastPathComponent(),
                base: original.deletingPathExtension().lastPathComponent,
                ext: original.pathExtension
            )
            do {
                try FileManager.default.moveItem(at: trashURL, to: destination)
                var restored = item
                restored.currentURL = destination
                let index = history.firstIndex { $0.date < restored.date } ?? history.count
                history.insert(restored, at: index)
                EditBackup.remember(restored.id, at: destination)
            } catch {
                Log.files.error("Undo trash failed: \(Log.code(error), privacy: .public)")
                failed = true
            }
        }
        saveHistory()
        shelf.show()
        shelf.relayoutSoon()
        if failed {
            shelf.showToast(Phrase("Не получилось вернуть — файл остался в Корзине", "Couldn’t restore — the file is still in the Trash"), symbol: "exclamationmark.triangle")
        }
    }

    /// Images and videos dropped on the shelf from Finder or another app.
    /// Files are not renamed or moved, the shelf just keeps them at hand.
    func addDropped(_ urls: [URL]) {
        followFiles()
        let known = Set(history.map { $0.currentURL.standardizedFileURL.path })
        let supported = urls.filter { url in
            url.isFileURL && HistoryItem.supported.contains(url.pathExtension.lowercased())
        }
        let unsupported = urls.filter { !supported.contains($0) }
        let fresh = supported.filter { !known.contains($0.standardizedFileURL.path) }
        guard !fresh.isEmpty else {
            guard !unsupported.isEmpty else { return }
            let formats = RedactResult.formats(unsupported)
            shelf.showToast(Phrase("Не поддерживается: \(formats)", "Not supported: \(formats)"), symbol: "exclamationmark.circle",
                            details: Self.names(unsupported))
            return
        }
        for url in fresh {
            let ext = url.pathExtension.lowercased()
            // An edited screenshot that has left the history can still be reverted.
            history.insert(HistoryItem(
                id: EditBackup.owner(of: url, besides: Set(history.map(\.id))) ?? UUID(),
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
        saveHistory()
        checkOriginals()
        let files = Phrase.count(fresh.count, ru: ("файл", "файла", "файлов"), en: ("file", "files"))
        shelf.showToast(
            unsupported.isEmpty ? Phrase("На полочке: +\(files.ru)", "Added \(files.en) to the shelf")
                : Phrase("На полочке: +\(files.ru) · не поддерживаются: \(unsupported.count)",
                         "Added \(files.en) to the shelf · not supported: \(unsupported.count)"),
            symbol: "tray.and.arrow.down",
            details: unsupported.isEmpty ? nil : Self.names(unsupported)
        )
        shelf.relayoutSoon()
    }

    private static func names(_ files: [URL]) -> Phrase {
        let names = files.map(\.lastPathComponent).joined(separator: ", ")
        return Phrase("Не поддерживаются: \(names)", "Not supported: \(names)")
    }

    /// Services → "ScreenShelf: Hide Private Info" for any images in Finder:
    /// adds them to the shelf and blurs private info (originals go to a backup).
    func redactFromService(_ urls: [URL]) {
        addDropped(urls)
        let paths = Set(urls.map { $0.standardizedFileURL.path })
        let items = history.filter { !$0.isVideo && paths.contains($0.currentURL.standardizedFileURL.path) }
        let taken = Set(items.map { $0.currentURL.standardizedFileURL.path })
        guard !urls.isEmpty else { return }
        shelf.show()
        redactPrivate(items, unsupported: urls.filter { !taken.contains($0.standardizedFileURL.path) })
    }

    /// Pin to the top or unpin. Pinned screenshots are never pushed out by new ones.
    func togglePin(_ item: HistoryItem) { setPinned(!item.isPinned, for: [item]) }

    func setPinned(_ pinned: Bool, for items: [HistoryItem]) {
        let ids = Set(items.map(\.id))
        for index in history.indices where ids.contains(history[index].id) {
            history[index].pinned = pinned ? true : nil
        }
        saveHistory()
        shelf.relayoutSoon()
    }

    @ObservationIgnored private var redactQueue: [HistoryItem] = []
    /// GIFs and unsupported files that came with the others: the result tells about them.
    @ObservationIgnored private var redactSkipped: [HistoryItem] = []
    @ObservationIgnored private var redactUnsupported: [URL] = []
    @ObservationIgnored private var redacting = false

    /// "Hide Private Info": blurs card numbers, phones, emails, amounts and tokens.
    /// These are regular edits: the original is backed up and everything can be adjusted in the editor.
    /// From a card on the shelf: the whole selection if the card is part of it.
    func redactPrivate(_ item: HistoryItem) { redactPrivate(redactTargets(for: item)) }

    func redactTargets(for item: HistoryItem) -> [HistoryItem] {
        (shelf.selection.contains(item.id) ? selectedItems : [item]).filter { !$0.isVideo }
    }

    /// The only way to hide private info in files: the shelf, History and Services come here.
    /// Pictures go one after another, because full-size ones take a lot of memory and two runs must not
    /// write one file. A new request joins the current run, and there is one result for all of it.
    /// unsupported: files from Finder that came with them, for the result.
    func redactPrivate(_ items: [HistoryItem], unsupported: [URL] = []) {
        let waiting = Set(redactQueue.map(\.id))
        let pictures = items.filter { !$0.isVideo && !$0.failed && !waiting.contains($0.id) }
        let animated = pictures.filter(\.hasManyFrames), fresh = pictures.filter { !animated.contains($0) }
        let hasOthers = !animated.isEmpty || !unsupported.isEmpty
        guard !fresh.isEmpty || (redacting && hasOthers) else {
            guard hasOthers else { return }
            var result = RedactResult()
            animated.forEach { result.skip($0) }
            result.unsupported = unsupported
            shelf.showToast(result.text, symbol: "exclamationmark.triangle", details: result.details)
            return
        }
        redactSkipped += animated
        redactUnsupported += unsupported
        redactQueue += fresh
        let count = redactQueue.count
        shelf.showToast(
            count == 1 ? Phrase("Ищу личное на скрине…", "Looking for private info…")
                : Phrase("Ищу личное: \(Phrase.screenshots(count).ru)…", "Looking for private info in \(Phrase.screenshots(count).en)…"),
            symbol: "eye.slash"
        )
        guard !redacting else { return }
        redacting = true
        Task {
            var result = RedactResult()
            while !redactQueue.isEmpty {
                let item = redactQueue.removeFirst()
                // It may have been renamed while the others were processed.
                let current = history.first { $0.id == item.id } ?? item
                let id = current.id, url = current.currentURL
                let outcome = await Task.detached(priority: .userInitiated) {
                    try? await Redactor.apply(itemID: id, url: url)
                }.value
                let saved = matchExtension(current)
                if saved.currentURL.pathExtension != current.currentURL.pathExtension { result.convert(saved) }
                let name = cleanName(of: saved, from: outcome?.texts ?? [])
                if case .hidden = outcome?.outcome { pictureChanged(name.item) }
                result.add(outcome?.outcome, name: name.change, for: name.item)
            }
            redacting = false
            redactSkipped.forEach { result.skip($0) }
            redactSkipped = []
            result.unsupported = redactUnsupported
            redactUnsupported = []
            showRedacted(result)
        }
    }

    /// macOS can't write WebP, so an edited one is a PNG inside, and a reverted one is a WebP again.
    private func matchExtension(_ item: HistoryItem) -> HistoryItem {
        var item = history.first { $0.id == item.id } ?? item
        let url = item.currentURL
        guard ["webp", "png"].contains(url.pathExtension.lowercased()),
              let type = CGImageSourceCreateWithURL(url as CFURL, nil).flatMap(CGImageSourceGetType) as String?,
              let ext = ["public.png": "png", "org.webmproject.webp": "webp"][type], ext != url.pathExtension.lowercased() else { return item }
        do {
            let new = FileOrganizer.uniqueURL(in: url.deletingLastPathComponent(), base: item.baseName, ext: ext)
            try FileManager.default.moveItem(at: url, to: new)
            item.currentURL = new
        } catch {
            Log.files.error("Changing an extension failed: \(Log.code(error), privacy: .public)")
            return item
        }
        if let index = history.firstIndex(where: { $0.id == item.id }) {
            history[index].currentURL = item.currentURL
            saveHistory()
        }
        EditBackup.remember(item.id, at: item.currentURL)
        return item
    }

    /// What is hidden on the picture must not stay in the name of the file, nor in the name to go back to.
    /// The file keeps its extension and never takes the name of another one.
    private func cleanName(of item: HistoryItem, from texts: [String]) -> (item: HistoryItem, change: PrivateName.Change) {
        var item = history.first { $0.id == item.id } ?? item
        func cleaned(_ base: String) -> String? { PrivateName.cleaned(base, of: texts, app: item.app, date: item.date) }
        let base = cleaned(item.baseName), isOriginalPrivate = cleaned(item.originalBase) != nil
        guard base != nil || isOriginalPrivate else { return (item, .unchanged) }
        do {
            if let base { item.currentURL = try renameFile(item.currentURL, base) }
        } catch {
            Log.files.error("Cleaning a name failed: \(Log.code(error), privacy: .public)")
            return (item, .failed)
        }
        if isOriginalPrivate { item.originalName = item.displayName }
        if let index = history.firstIndex(where: { $0.id == item.id }) {
            history[index].currentURL = item.currentURL
            history[index].originalName = item.originalName
            saveHistory()
        }
        EditBackup.remember(item.id, at: item.currentURL)
        FloatingShotController.shared.refresh(item)
        // The text was being read from the file with the old name.
        if textUpdates[item.id] != nil { updateSearchText(item) }
        return (item, base == nil ? .unchanged : .cleaned)
    }

    private func showRedacted(_ result: RedactResult) {
        // The names now: some may have changed since.
        let hidden = result.hidden.map { item in history.first { $0.id == item.id } ?? item }
        let note = hidden.isEmpty ? nil : ShelfToast.Note(
            text: hidden.count == 1 ? Phrase("Оригинал на этом Маке", "The original is kept on this Mac")
                : Phrase("Оригиналы на этом Маке", "Originals are kept on this Mac"),
            buttonTitle: hidden.count == 1 ? Phrase("Удалить оригинал…", "Delete Original…") : Phrase("Удалить оригиналы…", "Delete Originals…")
        ) { AppState.shared.deleteOriginals(of: hidden) }
        if result.total == 1, let item = hidden.first {
            copy(item)
            shelf.showToast(
                result.text,
                symbol: result.isIncomplete ? "exclamationmark.triangle" : "eye.slash",
                actionTitle: Phrase("Поправить", "Adjust"),
                note: note
            ) { AppState.shared.openEditor(item) }
        } else {
            copyFiles(hidden)
            shelf.showToast(result.text, symbol: !result.isIncomplete ? (hidden.isEmpty ? "checkmark.shield" : "eye.slash")
                : "exclamationmark.triangle", details: result.details, note: note)
        }
    }

    /// Tests answer instead of the user.
    @ObservationIgnored lazy var confirmDeleteOriginal: (Int) -> Bool = { [unowned self] in askToDeleteOriginal($0) }

    /// The screenshots stay as they are now, for good. Only at the user's request.
    func deleteOriginals(of items: [HistoryItem]) {
        let edited = items.filter(hasEditBackup)
        guard !edited.isEmpty, confirmDeleteOriginal(edited.count) else { return }
        // They work with the original right now.
        let busy = Set(openEditors.keys).union(redacting ? edited.map(\.id) : [])
        guard busy.isDisjoint(with: edited.map(\.id)) else {
            shelf.showToast(Phrase("Оригинал не удалён: сначала закрой редактор", "Original not deleted: close the editor first"),
                            symbol: "exclamationmark.triangle")
            return
        }
        edited.forEach { EditBackup.remove($0.id) }
        let left = edited.filter(hasEditBackup).count
        shelf.showToast(
            left > 0 ? Phrase("Не получилось удалить: \(left)", "Couldn’t delete: \(left)")
                : edited.count == 1 ? Phrase("Оригинал удалён", "Original deleted")
                : Phrase("Оригиналы удалены: \(edited.count)", "Originals deleted: \(edited.count)"),
            symbol: left > 0 ? "exclamationmark.triangle" : "checkmark.circle.fill"
        )
    }

    private func askToDeleteOriginal(_ count: Int) -> Bool {
        shelf.hold("dialog")
        defer { shelf.release("dialog") }
        NSApp.comeForward()
        let alert = NSAlert()
        alert.messageText = count == 1 ? tr("Удалить оригинал?", "Delete the original?")
            : tr("Удалить оригиналы (\(count))?", "Delete the originals (\(count))?")
        alert.informativeText = tr(
            "Скрин останется таким, как сейчас. Снять размытие, поправить старые правки или вернуть его как было уже не получится.",
            "The screenshot stays as it is now. You won’t be able to remove the blur, change earlier edits or revert it."
        )
        alert.addButton(withTitle: tr("Отмена", "Cancel")).keyEquivalent = "\u{1b}"
        alert.addButton(withTitle: tr("Удалить", "Delete")).hasDestructiveAction = true
        return alert.runModal() == .alertSecondButtonReturn
    }

    /// Translates screenshot text into the interface language (or the other one if it already matches) with the system translator, offline.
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
                Log.ocr.error("Translate failed: \(Log.code(error), privacy: .public)")
                shelf.showToast(message, symbol: "exclamationmark.circle")
            }
        }
    }

    private func showTranslation(_ result: ScreenTranslator.Result) {
        shelf.hold("dialog")
        defer { shelf.release("dialog") }
        NSApp.comeForward()
        let alert = NSAlert()
        alert.messageText = tr("Перевод: \(result.sourceName) → \(result.targetName)",
                               "Translation: \(result.sourceName) → \(result.targetName)")
        alert.informativeText = String(result.text.prefix(2000))
        alert.addButton(withTitle: tr("Скопировать", "Copy"))
        alert.addButton(withTitle: tr("Закрыть", "Close"))
        if alert.runModal() == .alertFirstButtonReturn {
            let pasteboard = AppProfile.pasteboard
            pasteboard.clearContents()
            pasteboard.setString(result.text, forType: .string)
            shelf.showToast(Phrase("Перевод скопирован", "Translation copied"), symbol: "doc.on.clipboard")
        }
    }

    /// Screen recording → GIF next to it, copied to the clipboard as a file so the animation survives.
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
            saveHistory()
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

    /// Recognizes all text on a screenshot and copies it to the clipboard.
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
            let pasteboard = AppProfile.pasteboard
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

    /// Finds links in the text and QR codes. Never opens anything without confirmation.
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
        NSApp.comeForward()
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
            let pasteboard = AppProfile.pasteboard
            pasteboard.clearContents()
            pasteboard.setString(links.map(\.absoluteString).joined(separator: "\n"), forType: .string)
            shelf.showToast(Phrase("Скопировано", "Copied"), symbol: "doc.on.clipboard")
        default:
            break
        }
    }

    /// Stitches the selected screenshots (oldest to newest) into one long image.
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
            saveHistory()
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
                EditBackup.remember(item.id, at: url)
                saveHistory()
            }
        } catch {
            Log.files.error("File operation failed: \(Log.code(error), privacy: .public)")
            shelf.showToast(Phrase("Не получилось переименовать — файл не изменён", "Couldn’t rename — the file is unchanged"), symbol: "exclamationmark.triangle")
        }
    }

    // MARK: Developer builds

    var buildTime: String {
        (Bundle.main.object(forInfoDictionaryKey: "ScreenShelfBuilt") as? String)?
            .replacingOccurrences(of: "-", with: " ") ?? "—"
    }

    /// Developer menu items appear only in local builds made from source.
    var isDeveloperBuild: Bool { projectURL != nil }

    func openDebugLog() {
        NSWorkspace.shared.open(DebugLog.url)
    }

    private var projectURL: URL? {
        (Bundle.main.object(forInfoDictionaryKey: "ScreenShelfProject") as? String)
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
    }

    /// Rebuilds the app from source and relaunches it.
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
                guard await settleEdits() else {
                    updating = false
                    return
                }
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

    /// Asks for release notes and publishes an update.
    func promptRelease() {
        guard !updating, projectURL != nil else { return }
        NSApp.comeForward()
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

    /// New version: bump the number, build, push the code, upload ScreenShelf.zip to Releases.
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

    /// Commits and pushes to GitHub.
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
                // Keep a reference to the process while it runs.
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

    // MARK: Settings

    func showSettings(tab: SettingsTab? = nil) {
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
        if let tab, let index = SettingsTab.allCases.firstIndex(of: tab) {
            WindowManager.shared.selectTab(index, id: "settings")
        }
    }

    // MARK: Feedback

    /// The draft lives here, so it stays when the tab or the window is closed.
    var feedbackKind = Feedback.Kind.idea
    var feedbackText = ""
    var feedbackError: Phrase?

    var feedback: Feedback {
        Feedback(kind: feedbackKind, text: feedbackText, appVersion: currentVersion, system: Feedback.currentSystem)
    }

    func sendFeedbackToTelegram() {
        let app = feedback.telegramAppURL(in: language)
        let installed = app.flatMap { NSWorkspace.shared.urlForApplication(toOpen: $0) } != nil
        openFeedback(installed ? app : feedback.telegramWebURL(in: language))
    }

    func sendFeedbackToGitHub() {
        openFeedback(feedback.gitHubURL)
    }

    /// The draft is kept: only the user knows whether it was really sent.
    private func openFeedback(_ url: URL?) {
        guard feedback.canSend else { return }
        let opened = url.map { NSWorkspace.shared.open($0) } ?? false
        feedbackError = opened ? nil : Phrase("Не получилось открыть. Напиши в Telegram: @\(Feedback.telegram)",
                                              "Couldn’t open the link. Write to @\(Feedback.telegram) in Telegram.")
    }

    func setLaunchAtLogin(_ on: Bool) {
        guard AppProfile.isReal else { return }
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
        // Shortcuts belong to the installed app.
        guard AppProfile.isReal else { return }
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
        guard copyLastHotKeyOn, AppProfile.isReal else { return }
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

    /// Copies the latest finished screenshot (not a video), with a short toast if the shelf is open.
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

    /// Combines the selected screenshots (oldest to newest) into one PDF next to the first one.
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
            let pasteboard = AppProfile.pasteboard
            pasteboard.clearContents()
            pasteboard.writeObjects([url as NSURL])
            shelf.showToast(Phrase("PDF готов и скопирован: \(url.lastPathComponent)", "PDF copied: \(url.lastPathComponent)"),
                            symbol: "doc.richtext", actionTitle: Phrase("Показать", "Show")) {
                NSWorkspace.shared.activateFileViewerSelecting([url])
            }
        }
    }
}
