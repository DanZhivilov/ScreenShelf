import AppKit
import SwiftUI

/// Menu bar icon: the letter S on a shelf with legs (plus a dot for new screenshots).
/// A template image, so macOS tints it for the light or dark appearance.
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

            // Shelf and legs (coordinates go bottom to top).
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

            // The letter S: SF Pro Rounded, the heaviest weight.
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

/// Menu bar icon that watches for new screenshots.
struct MenuBarLabel: View {
    @Environment(AppState.self) private var state

    var body: some View {
        Image(nsImage: MenuBarIcon.image(
            dot: state.showNewDot && state.hasNewScreens, language: state.language
        ))
        // Next to the installed app they would look the same.
        if AppProfile.testFolder != nil { Text(verbatim: "Test") }
    }
}
