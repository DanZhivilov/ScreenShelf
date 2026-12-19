import AppKit

/// «Поверх всех окон»: скрин висит маленьким окошком над остальными — удобно сверяться,
/// пока работаешь. Таскается за любое место, меняет размер за край, двойной клик или Esc — закрыть,
/// правый клик — копировать, прозрачность, закрыть. Картинка в памяти только пока окошко открыто.
@MainActor
final class FloatingShotController {
    static let shared = FloatingShotController()

    private var panels: [FloatingShotPanel] = []

    func show(_ url: URL) {
        guard let image = NSImage(contentsOf: url), image.size.width > 0, image.size.height > 0 else { return }
        let screen = ShelfController.cursorScreen().visibleFrame
        let factor = min(1, screen.width * 0.5 / image.size.width, screen.height * 0.5 / image.size.height)
        let size = NSSize(
            width: max(120, (image.size.width * factor).rounded()),
            height: max(80, (image.size.height * factor).rounded())
        )
        // Каждое следующее окошко — чуть смещено, чтобы не лечь ровно поверх прошлого.
        let shift = CGFloat(panels.count % 6) * 24
        let origin = NSPoint(x: screen.midX - size.width / 2 + shift, y: screen.midY - size.height / 2 - shift)

        let panel = FloatingShotPanel(
            contentRect: NSRect(origin: origin, size: size),
            styleMask: [.borderless, .nonactivatingPanel, .resizable],
            backing: .buffered,
            defer: false
        )
        panel.level = .floating
        panel.isFloatingPanel = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.contentAspectRatio = size
        panel.minSize = NSSize(width: 80, height: 60)

        let view = FloatingShotView(frame: NSRect(origin: .zero, size: size))
        view.image = image
        view.fileURL = url
        view.imageScaling = .scaleProportionallyUpOrDown
        view.autoresizingMask = [.width, .height]
        view.wantsLayer = true
        view.layer?.cornerRadius = 10
        view.layer?.masksToBounds = true
        view.layer?.borderWidth = 1
        view.layer?.borderColor = NSColor.white.withAlphaComponent(0.25).cgColor
        view.setAccessibilityLabel("Скрин поверх всех окон")
        panel.contentView = view
        panel.onClose = { [weak self, weak panel] in
            guard let self, let panel else { return }
            self.panels.removeAll { $0 === panel }
        }

        panels.append(panel)
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18
            panel.animator().alphaValue = 1
        }
    }
}

final class FloatingShotPanel: NSPanel {
    var onClose: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Esc — закрыть.
    override func cancelOperation(_ sender: Any?) {
        close()
    }

    override func close() {
        contentView = nil // отпускаем картинку сразу
        super.close()
        onClose?()
        onClose = nil
    }
}

final class FloatingShotView: NSImageView {
    var fileURL: URL?

    override var mouseDownCanMoveWindow: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount >= 2 {
            window?.close()
            return
        }
        window?.makeKey()
        window?.performDrag(with: event)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        menu.addItem(item("Копировать", #selector(copyImage)))
        menu.addItem(item("Показать в Finder", #selector(revealFile)))
        menu.addItem(.separator())
        for (title, value) in [("Прозрачность 100%", 1.0), ("Прозрачность 70%", 0.7), ("Прозрачность 40%", 0.4)] {
            let entry = item(title, #selector(setOpacity(_:)))
            entry.representedObject = value
            entry.state = abs((window?.alphaValue ?? 1) - CGFloat(value)) < 0.01 ? .on : .off
            menu.addItem(entry)
        }
        menu.addItem(.separator())
        menu.addItem(item("Закрыть", #selector(closeWindow)))
        return menu
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        return entry
    }

    @objc private func copyImage() {
        guard let image else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([image])
    }

    @objc private func revealFile() {
        guard let fileURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([fileURL])
    }

    @objc private func setOpacity(_ sender: NSMenuItem) {
        guard let value = sender.representedObject as? Double else { return }
        window?.alphaValue = CGFloat(value)
    }

    @objc private func closeWindow() {
        window?.close()
    }
}
