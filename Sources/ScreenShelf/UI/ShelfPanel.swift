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
        return panel
    }

    // Нужно для поля переименования.
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
@Observable
final class ShelfController {
    var pinned = false {
        didSet { pinned ? cancelHide() : scheduleHide() }
    }
    var hovering = false {
        didSet { hovering ? cancelHide() : scheduleHide() }
    }
    var renamingID: UUID? {
        didSet { renamingID == nil ? scheduleHide() : cancelHide() }
    }

    /// Состояние карточек хранится здесь, а не в @State
    /// (макрос @State недоступен без полного Xcode).
    var hoveringID: UUID?
    var selection: Set<UUID> = [] {
        didSet { selection.isEmpty ? scheduleHide() : cancelHide() }
    }
    var draft = ""
    var thumbnails: [UUID: NSImage] = [:]

    @ObservationIgnored private var panel: ShelfPanel?
    @ObservationIgnored private var hideTask: Task<Void, Never>?

    var isVisible: Bool { panel != nil }

    func toggle() {
        isVisible ? hide() : show()
    }

    func show() {
        if let panel {
            panel.orderFrontRegardless()
            relayout()
            scheduleHide()
            return
        }

        let hosting = NSHostingController(rootView: ShelfView().environment(AppState.shared))
        let newPanel = ShelfPanel.make()
        newPanel.contentViewController = hosting
        hosting.view.layoutSubtreeIfNeeded()
        let size = hosting.view.fittingSize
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
        cancelHide()
        renamingID = nil
        hoveringID = nil
        selection = []
        thumbnails = [:]
        NSAnimationContext.runAnimationGroup({ context in
            context.duration = 0.2
            current.animator().alphaValue = 0
        }, completionHandler: {
            MainActor.assumeIsolated {
                current.orderOut(nil)
                current.contentViewController = nil
            }
        })
    }

    var anchorView: NSView? { panel?.contentView }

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

    private func relayout() {
        guard let panel, let view = panel.contentView else { return }
        view.layoutSubtreeIfNeeded()
        let frame = targetFrame(size: view.fittingSize, screen: panel.screen ?? Self.cursorScreen())
        panel.setFrame(frame, display: true, animate: false)
    }

    private func scheduleHide() {
        cancelHide()
        guard panel != nil, !pinned, !hovering, renamingID == nil, selection.isEmpty,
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
