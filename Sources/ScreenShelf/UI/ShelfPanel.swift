import AppKit
import Observation
import SwiftUI

/// Floating panel: above all windows and full-screen apps, never takes focus.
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
        // Accept the mouse everywhere, even on translucent glass.
        panel.ignoresMouseEvents = false
        return panel
    }

    // Needed for the rename field.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Another app or window: the name is ready, and the shelf doesn't wait for the field any more.
    override func resignKey() {
        super.resignKey()
        AppState.shared.shelf.commitRename()
    }
}

/// Short toast at the bottom of the shelf: "Text copied", "Moved to Trash" with Undo.
struct ShelfToast: Identifiable {
    let id = UUID()
    let text: Phrase
    let symbol: String
    let actionTitle: Phrase?
    let action: (@MainActor () -> Void)?
    /// The tooltip, if the text itself doesn't say everything.
    var details: Phrase?
    /// The second line with a button of its own.
    var note: Note?

    struct Note {
        let text: Phrase
        let buttonTitle: Phrase
        let action: @MainActor () -> Void
    }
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
                relayoutSoon() // shrink if something under the mouse was deleted
            }
        }
    }
    private(set) var renamingID: UUID? {
        didSet { renamingID == nil ? scheduleHide() : cancelHide() }
    }
    @ObservationIgnored private var oldName = ""

    func beginRename(_ item: HistoryItem) {
        guard renamingID != item.id else { return }
        commitRename()
        // Saving the previous name doesn't change this one.
        oldName = item.baseName
        draft = oldName
        renamingID = item.id
    }

    /// Return, a click elsewhere, another app or the end of the shelf. A name that nobody has changed stays as it is.
    func commitRename() {
        guard let id = renamingID else { return }
        renamingID = nil
        guard draft != oldName, let item = AppState.shared.history.first(where: { $0.id == id }) else { return }
        AppState.shared.rename(item, to: draft)
    }

    /// Esc.
    func cancelRename() { renamingID = nil }

    /// Card state is stored here instead of @State
    /// (the @State macro isn't available without full Xcode).
    var hoveringID: UUID?
    /// Windows that keep the shelf open (Settings, editors).
    /// A set, not a flag: when one window closes, the others still hold the shelf.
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
    /// Search the whole history: by name, app and text on the screenshot.
    var searching = false {
        didSet { searching ? cancelHide() : scheduleHide() }
    }
    var query = ""
    /// Files are being dragged over the shelf, so highlight the edge.
    var dropTargeted = false {
        didSet { dropTargeted ? cancelHide() : scheduleHide() }
    }

    func beginSearch() {
        searching = true
    }

    func endSearch() {
        searching = false
        query = ""
        relayoutSoon()
    }
    /// The shelf doesn't hide while a toast is visible (leaves time to click Undo).
    var toast: ShelfToast? {
        didSet { toast == nil ? scheduleHide() : cancelHide() }
    }
    @ObservationIgnored private var toastTask: Task<Void, Never>?

    func showToast(_ text: Phrase, symbol: String = "checkmark.circle.fill",
                   actionTitle: Phrase? = nil, details: Phrase? = nil, note: ShelfToast.Note? = nil,
                   action: (@MainActor () -> Void)? = nil) {
        let next = ShelfToast(text: text, symbol: symbol, actionTitle: actionTitle, action: action, details: details, note: note)
        toast = next
        if panel == nil { show() }
        AccessibilityNotification.Announcement(text.text).post()
        toastTask?.cancel()
        // Toasts with a button, details or in progress stay longer, a short "Copied" doesn't linger.
        let seconds = details != nil || note != nil ? 8.0 : actionTitle != nil || text.ru.hasSuffix("…") ? 5.0 : 2.5
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled, let self, self.toast?.id == next.id else { return }
            self.toast = nil
            self.relayout()
        }
        relayoutSoon()
    }

    func runToastAction() { closeToast(running: toast?.action) }
    func runToastNote() { closeToast(running: toast?.note?.action) }

    private func closeToast(running action: (@MainActor () -> Void)?) {
        toastTask?.cancel()
        toast = nil
        action?()
        relayoutSoon()
    }

    /// Stay out of screenshots and screen recordings (if turned on in Settings).
    func applySharing() {
        panel?.sharingType = AppState.shared.hideFromCapture ? .none : .readOnly
    }

    @ObservationIgnored private var panel: ShelfPanel?
    @ObservationIgnored private var motion: ShelfMotion?

    @ObservationIgnored private var tintView: NSView?

    /// The color lies under the glass: highlights and refraction stay above it.
    /// The native tintColor doesn't work here: macOS turns it gray while the window is inactive,
    /// and the shelf never takes focus.
    func applyTint() {
        tintView?.layer?.backgroundColor = AppState.shared.shelfTintColor
            .map { NSColor($0).withAlphaComponent(0.55).cgColor }
    }

    /// Where the window is moving (or already is).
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

    // MARK: Keyboard (when the shelf is opened with the hot key, like Spotlight)

    /// The screenshot selected with arrow keys; the list scrolls to it.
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

    /// nil means the shelf handled the key; otherwise the event goes on (for example, to a text field).
    func handleKey(_ event: NSEvent) -> NSEvent? {
        guard let panel, panel.isKeyWindow, event.window === panel else { return event }
        // Typing in the rename or search field: don't interfere.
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
        case 49: // Space: view above all windows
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
            // By key position, so it works on a Russian layout too.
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
        guard AppProfile.hasInterface else { return }
        AppState.shared.pruneMissing()
        if let panel {
            panel.orderFrontRegardless()
            relayout()
            scheduleHide()
            return
        }

        let hosting = NSHostingView(rootView: ShelfView().environment(AppState.shared))
        hosting.sizingOptions = [] // the window sets the size
        let size = contentSize()

        // Native Liquid Glass: the system draws highlights, the edge and background adaptation.
        // The window root stays still, and the container inside it scales on appearance.
        let root = NSView(frame: NSRect(origin: .zero, size: size))
        root.wantsLayer = true
        let container = NSView(frame: root.bounds)
        container.autoresizingMask = [.width, .height]
        root.addSubview(container)
        // Glass draws its own shadow, but the window clips it to a rectangle and leaves dark corners.
        // Clip to the glass shape and let the window provide the outer shadow.
        container.wantsLayer = true
        container.layer?.cornerRadius = ShelfView.cornerRadius
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        let glass = NSGlassEffectView(frame: container.bounds)
        glass.cornerRadius = ShelfView.cornerRadius
        glass.autoresizingMask = [.width, .height]
        glass.contentView = hosting
        if #available(macOS 27.0, *) {
            glass.effectIsInteractive = true // glass response to the mouse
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
        commitRename()
        panel = nil
        currentTarget = nil
        cancelHide()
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
            _ = leaving // keep it until the animation ends
        }
    }

    var anchorView: NSView? { panel?.contentView }

    @ObservationIgnored private var resizeStart: (mouse: NSPoint, width: Double, height: Double)?

    /// Resizing by the mouse position on screen:
    /// the window sticks to the bottom right corner, so left is wider and up is taller.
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

    /// Immediately, without animation, while the corner is being dragged.
    func relayoutNow() {
        relayout(animated: false)
    }

    private func contentSize() -> NSSize {
        let state = AppState.shared
        let needed = ShelfView.listHeight(forCards: max(state.visibleShelfItems.count, 1))
        return NSSize(
            width: CGFloat(state.shelfWidth),
            height: ShelfView.height(list: CGFloat(min(needed, state.shelfListHeight))) + (toast?.note == nil ? 0 : ShelfView.noteHeight)
        )
    }

    private func relayout(animated: Bool = true) {
        guard let panel, let current = currentTarget else { return }
        var size = contentSize()
        // Don't shrink under the mouse, or cards would slip from the cursor when deleting several in a row.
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

    /// Tests have no window.
    @ObservationIgnored var countsWithoutWindow = false
    var isAboutToHide: Bool { hideTask != nil }

    /// Starts the countdown if nothing keeps the shelf on the screen.
    func scheduleHide() {
        cancelHide()
        guard panel != nil || countsWithoutWindow, !pinned, !hovering, !holdOpen, !dropTargeted, renamingID == nil,
              selection.isEmpty, toast == nil, !searching, AppState.shared.pending.isEmpty else { return }
        let seconds = AppState.shared.autoHideSeconds
        hideTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            self?.hide()
        }
    }

    func cancelHide() {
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
