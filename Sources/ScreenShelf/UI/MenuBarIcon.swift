import AppKit

/// Значок в строке меню: буква S на полке с ножками.
/// Шаблонное изображение — macOS сама красит его под светлую/тёмную тему.
enum MenuBarIcon {
    static let image: NSImage = {
        let size = NSSize(width: 20, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setStroke()

            // Полка и ножки (координаты снизу вверх).
            let shelf = NSBezierPath()
            shelf.lineWidth = 1.6
            shelf.lineCapStyle = .round
            shelf.lineJoinStyle = .round
            shelf.move(to: NSPoint(x: 1.5, y: 3.6))
            shelf.line(to: NSPoint(x: 18.5, y: 3.6))
            shelf.move(to: NSPoint(x: 4, y: 3.6))
            shelf.line(to: NSPoint(x: 4, y: 0.8))
            shelf.move(to: NSPoint(x: 16, y: 3.6))
            shelf.line(to: NSPoint(x: 16, y: 0.8))
            shelf.stroke()

            // Буква S — SF Pro Rounded, максимально жирная.
            let base = NSFont.systemFont(ofSize: 14, weight: .black)
            let font = base.fontDescriptor.withDesign(.rounded)
                .flatMap { NSFont(descriptor: $0, size: 14) } ?? base
            let letter = NSAttributedString(string: "S", attributes: [
                .font: font,
                .foregroundColor: NSColor.black,
            ])
            let width = letter.size().width
            let baseline: CGFloat = 6.2
            letter.draw(at: NSPoint(x: (size.width - width) / 2, y: baseline + font.descender))
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "ScreenShelf"
        return image
    }()
}
