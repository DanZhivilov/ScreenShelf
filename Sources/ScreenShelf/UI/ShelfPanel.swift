import AppKit
import Observation
import SwiftUI

/// Плавающая панель: поверх всех окон и полноэкранных приложений, не забирает фокус.
final class ShelfPanel: NSPanel {
    static func make() -> ShelfPanel {
        let panel = ShelfPanel(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .none
        // Принимать мышь везде, даже на полупрозрачном стекле.
        panel.ignoresMouseEvents = false
        return panel
    }

    // Нужно для поля переименования.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// Короткая плашка внизу полочки: «Текст скопирован», «Удалено — Вернуть».
struct ShelfToast: Identifiable {
    let id = UUID()
    let text: Phrase
    let symbol: String
    let actionTitle: Phrase?
    let action: (@MainActor () -> Void)?
}

@MainActor
@Observable
final class ShelfController {
    var pinned = false {
        didSet { pinned ? cancelHide() : scheduleHide() }
    }
    var hovering = false {
        didSet {
            if hovering {
                cancelHide()
                AppState.shared.hasNewScreens = false
            } else {
                scheduleHide()
                relayoutSoon() // сжаться, если под мышкой что-то удалили
            }
        }
    }
    var renamingID: UUID? {
        didSet { renamingID == nil ? scheduleHide() : cancelHide() }
    }

    /// Состояние карточек хранится здесь, а не в @State
    /// (макрос @State недоступен без полного Xcode).
    var hoveringID: UUID?
    /// Окна, пока открыты которые полочка не прячется (настройки, редакторы).
    /// Набор, а не флаг: закрыли одно окно — остальные продолжают держать.
    private var holders: Set<String> = [] {
        didSet { holders.isEmpty ? scheduleHide() : cancelHide() }
    }
    var holdOpen: Bool { !holders.isEmpty }

    func hold(_ id: String) { holders.insert(id) }
    func release(_ id: String) { holders.remove(id) }
    var selection: Set<UUID> = [] {
        didSet { selection.isEmpty ? scheduleHide() : cancelHide() }
    }
    var draft = ""
    var thumbnails: [UUID: NSImage] = [:]
    /// Поиск по всей истории: по имени, приложению и тексту на скрине.
    var searching = false {
        didSet { searching ? cancelHide() : scheduleHide() }
    }
    var query = ""
    /// Над полочкой тащат файлы — подсвечиваем край.
    var dropTargeted = false

    func beginSearch() {
        searching = true
    }

    func endSearch() {
        searching = false
        query = ""
        relayoutSoon()
    }
    /// Пока видна плашка — полочка не прячется (чтобы успеть нажать «Вернуть»).
    var toast: ShelfToast? {
        didSet { toast == nil ? scheduleHide() : cancelHide() }
    }
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    func showToast(_ text: Phrase, symbol: String = "checkmark.circle.fill",
                   actionTitle: Phrase? = nil, action: (@MainActor () -> Void)? = nil) {
        let next = ShelfToast(text: text, symbol: symbol, actionTitle: actionTitle, action: action)
        toast = next
        if panel == nil { show() }
        AccessibilityNotification.Announcement(text.text).post()
        toastTask?.cancel()
        // Кнопку («Вернуть») и «Делаю…» держим дольше, короткое «Скопировано» — не задерживаем.
        let seconds = actionTitle != nil || text.ru.hasSuffix("…") ? 5.0 : 2.5
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, self.toast?.id == next.id else { return }
            self.toast = nil
            self.relayout()
        }
        relayoutSoon()
    }

    func runToastAction() {
        let action = toast?.action
        toastTask?.cancel()
        toast = nil
        action?()
        relayoutSoon()
    }

    /// Не попадать в скриншоты и запись экрана (если включено в настройках).
    func applySharing() {
        panel?.sharingType = AppState.shared.hideFromCapture ? .none : .readOnly
    }

    @ObservationIgnored private var panel: ShelfPanel?
    @ObservationIgnored private var motion: ShelfMotion?

    @ObservationIgnored private var tintView: NSView?

    /// Цвет лежит под стеклом: блики и преломление остаются поверх него.
    /// Родной tintColor не подходит — macOS делает его серым, пока окно неактивно,
    /// а полочка фокус не забирает.
    func applyTint() {
        tintView?.layer?.backgroundColor = AppState.shared.shelfTintColor
            .map { NSColor($0).withAlphaComponent(0.55).cgColor }
    }

    /// Куда окно едет (или уже приехало).
    @ObservationIgnored private var currentTarget: NSRect?
    @ObservationIgnored private var hideTask: Task<Void, Never>?

    var isVisible: Bool { panel != nil }

    func toggle() {
        if isVisible {
            hide()
        } else {
            AppState.shared.hasNewScreens = false
            show()
            activateKeyboard()
        }
    }

    // MARK: Клавиатура (когда полочку открыли хоткеем, как Spotlight)

    /// Скрин, выбранный стрелками, — к нему прокручивается список.
    var keyboardFocusID: UUID?
    @ObservationIgnored private var keyMonitor: Any?

    func activateKeyboard() {
        guard let panel else { return }
        panel.makeKey()
        if keyMonitor == nil {
            keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
                MainActor.assumeIsolated {
                    AppState.shared.shelf.handleKey(event)
                }
            }
        }
        if hoveringID == nil, let first = AppState.shared.readyShelfItems.first {
            hoveringID = first.id
            keyboardFocusID = first.id
        }
    }

    private func deactivateKeyboard() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
        }
        keyMonitor = nil
        keyboardFocusID = nil
    }

    /// nil — клавиша обработана полочкой; иначе событие идёт дальше (например, в поле ввода).
    func handleKey(_ event: NSEvent) -> NSEvent? {
        guard let panel, panel.isKeyWindow, event.window === panel else { return event }
        // Печатают в поле переименования или поиска — не мешаем.
        if panel.firstResponder is NSText { return event }
        let state = AppState.shared
        let items = state.readyShelfItems
        let index = items.firstIndex { $0.id == hoveringID }
        func focus(_ newIndex: Int) {
            guard items.indices.contains(newIndex) else { return }
            hoveringID = items[newIndex].id
            keyboardFocusID = items[newIndex].id
        }
        let command = event.modifierFlags.contains(.command)
        switch event.keyCode {
        case 125: // ↓
            focus(min((index ?? -1) + 1, items.count - 1))
        case 126: // ↑
            focus(max((index ?? items.count) - 1, 0))
        case 36, 76: // Enter
            if let index { state.open(items[index]) }
        case 49: // Пробел — посмотреть поверх всех окон
            if let index, !items[index].isVideo {
                FloatingShotController.shared.show(items[index].currentURL)
            } else if let index {
                state.open(items[index])
            }
        case 51, 117: // ⌫
            if let index {
                let next = index + 1 < items.count ? items[index + 1].id : (index > 0 ? items[index - 1].id : nil)
                state.trash(items[index])
                hoveringID = next
                keyboardFocusID = next
            }
        case 53: // Esc
            hide()
        default:
            // По положению клавиш — чтобы работало и на русской раскладке.
            if command, event.keyCode == 3 { // F
                beginSearch()
                return nil
            }
            if command, event.keyCode == 8, let index { // C
                state.copy(items[index])
                showToast(Phrase("Скопировано", "Copied"), symbol: "doc.on.doc")
                return nil
            }
            return event
        }
        return nil
    }

    func show() {
        AppState.shared.pruneMissing()
        if let panel {
            panel.orderFrontRegardless()
            relayout()
            scheduleHide()
            return
        }

        let hosting = NSHostingView(rootView: ShelfView().environment(AppState.shared))
        hosting.sizingOptions = [] // размер задаёт окно
        let size = contentSize()

        // Родной Liquid Glass: блики, край и подстройку под фон рисует система.
        // Корень окна неподвижен, а container внутри него масштабируется при появлении.
        let root = NSView(frame: NSRect(origin: .zero, size: size))
        root.wantsLayer = true
        let container = NSView(frame: root.bounds)
        container.autoresizingMask = [.width, .height]
        root.addSubview(container)
        // Стекло рисует и свою тень, но окно режет её прямоугольником — остаются тёмные уголки.
        // Обрезаем по форме стекла, а тень снаружи даёт окно.
        container.wantsLayer = true
        container.layer?.cornerRadius = ShelfView.cornerRadius
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        let glass = NSGlassEffectView(frame: container.bounds)
        glass.cornerRadius = ShelfView.cornerRadius
        glass.autoresizingMask = [.width, .height]
        glass.contentView = hosting
        if #available(macOS 27.0, *) {
            glass.effectIsInteractive = true // отклик стекла на мышь
        }
        let tint = NSView(frame: container.bounds)
        tint.autoresizingMask = [.width, .height]
        tint.wantsLayer = true
        tintView = tint
        applyTint()
        container.addSubview(tint)
        container.addSubview(glass)

        let corner = ResizeCornerView(frame: NSRect(x: 0, y: size.height - 30, width: 30, height: 30))
        corner.autoresizingMask = [.maxXMargin, .minYMargin]
        corner.onDrag = { [weak self] in self?.dragResize() }
        corner.onEnd = { [weak self] in self?.endResize() }
        corner.onDoubleClick = { AppState.shared.resetShelfSize() }
        corner.onHover = { [weak self] in self?.hovering = true }
        container.addSubview(corner)

        let newPanel = ShelfPanel.make()
        newPanel.sharingType = AppState.shared.hideFromCapture ? .none : .readOnly
        newPanel.contentView = root
        let frame = targetFrame(size: size, screen: Self.cursorScreen())
        newPanel.setFrame(frame, display: false)
        let motion = ShelfMotion(panel: newPanel, view: container)
        newPanel.orderFrontRegardless()
        panel = newPanel
        self.motion = motion
        currentTarget = frame
        motion.animate(to: 1)
        scheduleHide()
    }

    func hide() {
        guard let current = panel else { return }
        panel = nil
        currentTarget = nil
        cancelHide()
        renamingID = nil
        hoveringID = nil
        toastTask?.cancel()
        toast = nil
        deactivateKeyboard()
        searching = false
        query = ""
        selection = []
        thumbnails = [:]
        let leaving = motion
        motion = nil
        tintView = nil
        leaving?.animate(to: 0) {
            current.orderOut(nil)
            current.contentView = nil
            _ = leaving // держим до конца анимации
        }
    }

    var anchorView: NSView? { panel?.contentView }

    @ObservationIgnored private var resizeStart: (mouse: NSPoint, width: Double, height: Double)?

    /// Изменение размера по положению мыши на экране:
    /// окно прижато к правому нижнему углу, поэтому влево — шире, вверх — выше.
    func dragResize() {
        let mouse = NSEvent.mouseLocation
        let state = AppState.shared
        if resizeStart == nil {
            resizeStart = (mouse, state.shelfWidth, state.shelfListHeight)
        }
        guard let start = resizeStart else { return }
        let dx = Double(mouse.x - start.mouse.x)
        let dy = Double(mouse.y - start.mouse.y)
        state.resizeShelf(width: start.width - dx, listHeight: start.height + dy)
    }

    func endResize() {
        resizeStart = nil
    }

    func toggleSelection(_ id: UUID) {
        if selection.contains(id) {
            selection.remove(id)
        } else {
            selection.insert(id)
        }
    }

    func makeKey() {
        panel?.makeKey()
    }

    func relayoutSoon() {
        DispatchQueue.main.async { [weak self] in
            MainActor.assumeIsolated {
                self?.relayout()
            }
        }
    }

    /// Сразу, без анимации, — когда тянут за уголок.
    func relayoutNow() {
        relayout(animated: false)
    }

    private func contentSize() -> NSSize {
        let state = AppState.shared
        let needed = ShelfView.listHeight(forCards: max(state.visibleShelfItems.count, 1))
        return NSSize(
            width: CGFloat(state.shelfWidth),
            height: ShelfView.height(list: CGFloat(min(needed, state.shelfListHeight)))
        )
    }

    private func relayout(animated: Bool = true) {
        guard let panel, let current = currentTarget else { return }
        var size = contentSize()
        // Под мышкой не сжимаемся: иначе карточки уезжают из-под курсора, когда удаляешь подряд.
        if animated, hovering { size.height = max(size.height, current.height) }
        let frame = targetFrame(size: size, screen: panel.screen ?? Self.cursorScreen())
        guard frame != current || !animated else { return }
        currentTarget = frame
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = animated && !reduceMotion ? 0.32 : 0
            context.timingFunction = CAMediaTimingFunction(controlPoints: 0.3, 0, 0.1, 1)
            panel.animator().setFrame(frame, display: true)
        }, completionHandler: {
            MainActor.assumeIsolated { panel.invalidateShadow() }
        })
    }

    private func scheduleHide() {
        cancelHide()
        guard panel != nil, !pinned, !hovering, !holdOpen, renamingID == nil, selection.isEmpty, toast == nil, !searching,
              AppState.shared.pending.isEmpty else { return }
        let seconds = AppState.shared.autoHideSeconds
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    private func cancelHide() {
        hideTask?.cancel()
        hideTask = nil
    }

    private func targetFrame(size: NSSize, screen: NSScreen) -> NSRect {
        let visible = screen.visibleFrame
        return NSRect(
            x: visible.maxX - size.width - 16,
            y: visible.minY + 16,
            width: size.width,
            height: size.height
        )
    }

    static func cursorScreen() -> NSScreen {
        let mouse = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens[0]
    }
}
