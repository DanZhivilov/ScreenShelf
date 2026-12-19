import AppKit

/// «Поверх всех окон»: скрин висит маленьким окошком над остальными — удобно сверяться,
/// пока работаешь. Таскается за любое место, меняет размер за край, двойной клик или Esc — закрыть,
/// правый клик — копировать, прозрачность, закрыть. Картинка в памяти только пока окошко открыто.
@MainActor
final class FloatingShotController {
    static let shared = FloatingShotController()

    private var panels: [FloatingShotPanel] = []

    func show(_ url: URL, pickColor: Bool = false) {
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
        view.picking = pickColor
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
    /// Режим пипетки: клик по пикселю копирует его цвет (HEX), окно не двигается.
    var picking = false {
        didSet { window?.invalidateCursorRects(for: self) }
    }
    /// Пиксели картинки — создаются при первом клике пипеткой, живут пока открыто окно.
    private var bitmap: NSBitmapImageRep?

    override var mouseDownCanMoveWindow: Bool { !picking }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func resetCursorRects() {
        if picking { addCursorRect(bounds, cursor: .crosshair) }
    }

    override func mouseDown(with event: NSEvent) {
        if picking {
            pickColor(at: convert(event.locationInWindow, from: nil))
            return
        }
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
        let pipette = item("Пипетка цвета", #selector(togglePicking))
        pipette.state = picking ? .on : .off
        menu.addItem(pipette)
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

    @objc private func togglePicking() {
        picking.toggle()
    }

    /// Цвет пикселя под курсором → «#RRGGBB» в буфер.
    private func pickColor(at point: NSPoint) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        if bitmap == nil, let image,
           let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            bitmap = NSBitmapImageRep(cgImage: cgImage)
        }
        guard let bitmap else { return }
        // Окно держит пропорции картинки, поэтому она заполняет его целиком.
        let x = Int((point.x / bounds.width) * CGFloat(bitmap.pixelsWide))
        let y = Int((1 - point.y / bounds.height) * CGFloat(bitmap.pixelsHigh))
        guard let color = bitmap.colorAt(
            x: min(max(x, 0), bitmap.pixelsWide - 1),
            y: min(max(y, 0), bitmap.pixelsHigh - 1)
        )?.usingColorSpace(.sRGB) else { return }
        let hex = String(
            format: "#%02X%02X%02X",
            Int((color.redComponent * 255).rounded()),
            Int((color.greenComponent * 255).rounded()),
            Int((color.blueComponent * 255).rounded())
        )
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(hex, forType: .string)
        AppState.shared.shelf.showToast("Цвет \(hex) скопирован", symbol: "eyedropper")
    }

    @objc private func closeWindow() {
        window?.close()
    }
}
