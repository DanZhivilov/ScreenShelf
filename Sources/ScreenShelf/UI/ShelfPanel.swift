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
    let text: String
    let symbol: String
    let actionTitle: String?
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
            }
        }
    }
    var renamingID: UUID? {
        didSet { renamingID == nil ? scheduleHide() : cancelHide() }
    }

    /// Состояние карточек хранится здесь, а не в @State
    /// (макрос @State недоступен без полного Xcode).
    var hoveringID: UUID?
    /// Держать полочку открытой (пока открыты настройки).
    var holdOpen = false {
        didSet { holdOpen ? cancelHide() : scheduleHide() }
    }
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

    func showToast(_ text: String, symbol: String = "checkmark.circle.fill",
                   actionTitle: String? = nil, action: (@MainActor () -> Void)? = nil) {
        let next = ShelfToast(text: text, symbol: symbol, actionTitle: actionTitle, action: action)
        toast = next
        if panel == nil { show() }
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 5_000_000_000)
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
    @ObservationIgnored private var hostingView: NSView?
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
            if command, event.charactersIgnoringModifiers?.lowercased() == "c", let index {
                state.copy(items[index])
                showToast("Скопировано", symbol: "doc.on.doc")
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
        hosting.layoutSubtreeIfNeeded()
        let size = hosting.fittingSize

        // Контейнер: родное стекло macOS с SwiftUI внутри, уголок изменения размера сверху.
        let container = NSView(frame: NSRect(origin: .zero, size: size))
        // Размытие того, что под полочкой. state = .active — работает всегда,
        // даже когда окно не в фокусе (иначе macOS делает его серым).
        let blur = NSVisualEffectView(frame: container.bounds)
        blur.material = .popover
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.maskImage = Self.roundedMask(radius: 22)
        blur.autoresizingMask = [.width, .height]
        container.addSubview(blur)

        hosting.frame = container.bounds
        hosting.autoresizingMask = [.width, .height]
        container.addSubview(hosting)

        let corner = ResizeCornerView(frame: NSRect(x: 0, y: size.height - 30, width: 30, height: 30))
        corner.autoresizingMask = [.maxXMargin, .minYMargin]
        corner.onDrag = { [weak self] in self?.dragResize() }
        corner.onEnd = { [weak self] in self?.endResize() }
        corner.onDoubleClick = { AppState.shared.resetShelfSize() }
        corner.onHover = { [weak self] in self?.hovering = true }
        container.addSubview(corner)

        let newPanel = ShelfPanel.make()
        newPanel.sharingType = AppState.shared.hideFromCapture ? .none : .readOnly
        newPanel.contentView = container
        hostingView = hosting
        let frame = targetFrame(size: size, screen: Self.cursorScreen())
        let reduceMotion = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion

        newPanel.setFrame(reduceMotion ? frame : frame.offsetBy(dx: 0, dy: -16), display: false)
        newPanel.alphaValue = 0
        newPanel.orderFrontRegardless()
        panel = newPanel

        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.25
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            newPanel.animator().alphaValue = 1
            if !reduceMotion {
                newPanel.animator().setFrame(frame, display: true)
            }
        }
        scheduleHide()
    }

    func hide() {
        guard let current = panel else { return }
        panel = nil
        hostingView = nil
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
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            current.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated {
                current.orderOut(nil)
                current.contentView = nil
            }
        })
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

    /// Маска со скруглёнными углами для размытия.
    private static func roundedMask(radius: CGFloat) -> NSImage {
        let side = radius * 2 + 1
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }

    func relayoutNow() {
        relayout()
    }

    private func relayout() {
        guard let panel, let hosting = hostingView else { return }
        hosting.layoutSubtreeIfNeeded()
        let frame = targetFrame(size: hosting.fittingSize, screen: panel.screen ?? Self.cursorScreen())
        panel.setFrame(frame, display: true, animate: false)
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
