import AppKit
import SwiftUI

/// Значок в строке меню: буква S на полке с ножками (+ точка, если есть новые скрины).
/// Шаблонное изображение — macOS сама красит его под светлую/тёмную тему.
enum MenuBarIcon {
    private static let image = make(description: "ScreenShelf")
    private static let withDot: [AppLanguage: NSImage] = {
        let description = Phrase("ScreenShelf — есть новые скрины", "ScreenShelf — new screenshots")
        return Dictionary(uniqueKeysWithValues: AppLanguage.allCases.map {
            ($0, make(dot: true, description: description.text(in: $0)))
        })
    }()

    static func image(dot: Bool, language: AppLanguage) -> NSImage {
        dot ? withDot[language] ?? image : image
    }

    private static func make(dot: Bool = false, description: String) -> NSImage {
        let size = NSSize(width: 21, height: 18)
        let image = NSImage(size: size, flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()

            // Полка и ножки (координаты снизу вверх).
            let shelf = NSBezierPath()
            shelf.lineWidth = 1.6
            shelf.lineCapStyle = .round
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
            letter.draw(at: NSPoint(x: (20 - width) / 2, y: 6.2 + font.descender))

            if dot {
                NSBezierPath(ovalIn: NSRect(x: 16.2, y: 12.6, width: 4.6, height: 4.6)).fill()
            }
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = description
        return image
    }
}

/// Значок в строке меню, следит за «новыми скринами».
struct MenuBarLabel: View {
    @Environment(AppState.self) private var state

    var body: some View {
        Image(nsImage: MenuBarIcon.image(
            dot: state.showNewDot && state.hasNewScreens, language: state.language
        ))
    }
}
