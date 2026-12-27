import AppKit

/// "Keep on Top": the screenshot floats in a small window above the others, handy for reference
/// while working. Drag it anywhere, resize by the edge, double-click or Esc to close,
/// right-click to copy, change opacity or close. The image is in memory only while the window is open.
@MainActor
final class FloatingShotController {
    static let shared = FloatingShotController()

    private var panels: [FloatingShotPanel] = []

    @discardableResult
    func show(_ url: URL, pickColor: Bool = false) -> Bool {
        show([url], pickColor: pickColor)
    }

    /// One screenshot gets a window of its size. Several become a cheat sheet, one below another:
    /// scroll with the wheel or two fingers, pinch to zoom.
    /// false: none of them could be opened.
    @discardableResult
    func show(_ urls: [URL], pickColor: Bool = false) -> Bool {
        guard let panel = makePanel(urls, pickColor: pickColor) else { return false }
        if urls.count > Self.maxImages {
            AppState.shared.shelf.showToast(Phrase("Поверх окон: \(Self.maxImages) из \(urls.count), больше не помещается",
                                                   "On top: \(Self.maxImages) of \(urls.count), that’s the most"),
                                            symbol: "exclamationmark.circle")
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : 0.18
            panel.animator().alphaValue = 1
        }
        return true
    }

    /// The picture of this screenshot has changed: its windows show the new one.
    func refresh(_ item: HistoryItem) {
        for panel in panels {
            let changed = panel.shots.filter { $0.itemID == item.id || $0.fileURL == item.currentURL }
            guard !changed.isEmpty, let image = Self.image(at: item.currentURL) else { continue }
            for shot in changed {
                shot.fileURL = item.currentURL
                shot.show(image)
            }
            panel.fitPicture()
        }
    }

    /// A downscaled copy (up to 2000 px): sharp on screen without wasting memory.
    private static func image(at url: URL) -> NSImage? {
        guard let pointSize = NSImage(contentsOf: url)?.size, pointSize.width > 0, pointSize.height > 0,
              let cg = Thumbnailer.cgImage(url: url, maxPixelSize: 2000)
        else { return nil }
        return NSImage(cgImage: cg, size: pointSize)
    }

    /// The window, not on the screen yet.
    func makePanel(_ urls: [URL], pickColor: Bool = false) -> FloatingShotPanel? {
        let shots = urls.prefix(Self.maxImages).compactMap { url in Self.image(at: url).map { (url: url, image: $0) } }
        let images = shots.map(\.image)
        guard !images.isEmpty else { return nil }

        let screen = ShelfController.cursorScreen().visibleFrame
        let widest = images.map(\.size.width).max() ?? 400
        let single = images.count == 1
        let width: CGFloat
        if single, let size = images.first?.size {
            let factor = min(1, screen.width * 0.5 / size.width, screen.height * 0.5 / size.height)
            width = max(120, (size.width * factor).rounded())
        } else {
            width = max(240, min(widest, screen.width * 0.36).rounded())
        }
        let contentHeight = images.reduce(0) { $0 + width * $1.size.height / $1.size.width }
            + CGFloat(images.count - 1) * SheetDocumentView.gap
        let height = max(80, min(contentHeight, screen.height * (single ? 0.5 : 0.75)).rounded())
        let size = NSSize(width: width, height: height)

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
        panel.minSize = NSSize(width: 120, height: 80)
        if single { panel.contentAspectRatio = size }

        let document = SheetDocumentView(frame: NSRect(origin: .zero, size: size))
        for (url, image) in shots {
            let view = FloatingShotView(frame: .zero)
            view.image = image
            view.fileURL = url
            view.itemID = AppState.shared.history.first { $0.currentURL == url }?.id
            view.imageScaling = .scaleProportionallyUpOrDown
            view.picking = pickColor
            document.addSubview(view)
        }

        let scroll = SheetScrollView(frame: NSRect(origin: .zero, size: size))
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = !single
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.allowsMagnification = true
        scroll.minMagnification = 1
        scroll.maxMagnification = 4
        scroll.documentView = document
        scroll.autoresizingMask = [.width, .height]
        scroll.wantsLayer = true
        scroll.layer?.cornerRadius = 10
        scroll.layer?.masksToBounds = true
        scroll.layer?.borderWidth = 1
        scroll.layer?.borderColor = NSColor.white.withAlphaComponent(0.25).cgColor
        scroll.layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        document.relayout(width: scroll.contentSize.width)
        panel.contentView = scroll

        panel.onClose = { [weak self, weak panel] in
            guard let self, let panel else { return }
            self.panels.removeAll { $0 === panel }
        }
        panels.append(panel)
        return panel
    }

    static let maxImages = 12
}

/// Cheat sheet screenshots, top to bottom, at full window width.
final class SheetDocumentView: NSView {
    static let gap: CGFloat = 6
    override var isFlipped: Bool { true }

    func relayout(width: CGFloat) {
        var y: CGFloat = 0
        for case let view as NSImageView in subviews {
            let size = view.image?.size ?? .zero
            let height = size.width > 0 ? (width * size.height / size.width).rounded() : 0
            view.frame = NSRect(x: 0, y: y, width: width, height: height)
            y += height + Self.gap
        }
        setFrameSize(NSSize(width: width, height: max(0, y - Self.gap)))
    }
}

/// When the window is resized, screenshots adapt to the new width.
final class SheetScrollView: NSScrollView {
    private var laidOutWidth: CGFloat = 0

    override func tile() {
        super.tile()
        let width = contentSize.width
        guard abs(width - laidOutWidth) > 0.5, let document = documentView as? SheetDocumentView else { return }
        laidOutWidth = width
        document.relayout(width: width)
    }
}

final class FloatingShotPanel: NSPanel {
    var onClose: (() -> Void)?

    var shots: [FloatingShotView] {
        ((contentView as? NSScrollView)?.documentView?.subviews ?? []).compactMap { $0 as? FloatingShotView }
    }

    /// After the picture was cropped or got a background. One screenshot keeps the width and the top left corner
    /// of its window, and several move apart inside.
    func fitPicture() {
        guard let scroll = contentView as? NSScrollView, let document = scroll.documentView as? SheetDocumentView else { return }
        if shots.count == 1, let size = shots.first?.image?.size, size.width > 0, size.height > 0 {
            let screen = (screen ?? NSScreen.main)?.visibleFrame.height ?? 900
            let ratio = size.width / size.height
            let height = max(minSize.height, min(frame.width / ratio, screen * 0.75))
            let fitted = NSSize(width: max(minSize.width, height * ratio).rounded(), height: height.rounded())
            if abs(fitted.width - frame.width) > 1 || abs(fitted.height - frame.height) > 1 {
                contentAspectRatio = size
                setFrame(NSRect(x: frame.minX, y: frame.maxY - fitted.height, width: fitted.width, height: fitted.height), display: true)
            }
        }
        document.relayout(width: scroll.contentSize.width)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Esc closes.
    override func cancelOperation(_ sender: Any?) {
        close()
    }

    override func close() {
        contentView = nil // release the image right away
        super.close()
        onClose?()
        onClose = nil
    }
}

final class FloatingShotView: NSImageView {
    var fileURL: URL?
    /// The file may be renamed while the window is open.
    var itemID: UUID?

    func show(_ new: NSImage) {
        image = new
        bitmap = nil
    }

    /// Color picker mode: clicking a pixel copies its color (HEX), the window doesn't move.
    var picking = false {
        didSet { window?.invalidateCursorRects(for: self) }
    }
    /// Image pixels, created on the first color picker click and kept while the window is open.
    private var bitmap: NSBitmapImageRep?

    override func accessibilityLabel() -> String? {
        tr("Скрин поверх всех окон", "Screenshot kept on top")
    }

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
        menu.addItem(item(tr("Копировать", "Copy"), #selector(copyImage)))
        menu.addItem(item(tr("Показать в Finder", "Show in Finder"), #selector(revealFile)))
        let pipette = item(tr("Пипетка цвета", "Color Picker"), #selector(togglePicking))
        pipette.state = picking ? .on : .off
        menu.addItem(pipette)
        menu.addItem(.separator())
        for (title, value) in [(tr("Прозрачность 100%", "Opacity 100%"), 1.0), (tr("Прозрачность 70%", "Opacity 70%"), 0.7), (tr("Прозрачность 40%", "Opacity 40%"), 0.4)] {
            let entry = item(title, #selector(setOpacity(_:)))
            entry.representedObject = value
            entry.state = abs((window?.alphaValue ?? 1) - CGFloat(value)) < 0.01 ? .on : .off
            menu.addItem(entry)
        }
        menu.addItem(.separator())
        menu.addItem(item(tr("Закрыть", "Close"), #selector(closeWindow)))
        return menu
    }

    private func item(_ title: String, _ action: Selector) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        return entry
    }

    @objc private func copyImage() {
        guard let image else { return }
        AppProfile.pasteboard.clearContents()
        // The window shows one frame, and the file has them all.
        if let fileURL, fileURL.pathExtension.lowercased() == "gif" {
            AppProfile.pasteboard.writeObjects([fileURL as NSURL])
        } else {
            AppProfile.pasteboard.writeObjects([image])
        }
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

    /// Color of the pixel under the cursor → "#RRGGBB" to the clipboard.
    private func pickColor(at point: NSPoint) {
        guard bounds.width > 0, bounds.height > 0 else { return }
        if bitmap == nil, let image,
           let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) {
            bitmap = NSBitmapImageRep(cgImage: cgImage)
        }
        guard let bitmap else { return }
        // The window keeps the image's aspect ratio, so the image fills it completely.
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
        AppProfile.pasteboard.clearContents()
        AppProfile.pasteboard.setString(hex, forType: .string)
        AppState.shared.shelf.showToast(Phrase("Цвет \(hex) скопирован", "Color \(hex) copied"), symbol: "eyedropper")
    }

    @objc private func closeWindow() {
        window?.close()
    }
}
