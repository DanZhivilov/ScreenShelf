import AppKit
import SwiftUI

/// Shelf glass color.
enum ShelfTint: String, CaseIterable, Identifiable {
    case none, blue, purple, pink, orange, green, custom

    /// Preset colors (circles in Settings).
    static var presets: [ShelfTint] { [.none, .blue, .purple, .pink, .orange, .green] }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return tr("Без цвета", "No color")
        case .blue: return tr("Синий", "Blue")
        case .purple: return tr("Фиолетовый", "Purple")
        case .pink: return tr("Розовый", "Pink")
        case .orange: return tr("Оранжевый", "Orange")
        case .green: return tr("Зелёный", "Green")
        case .custom: return tr("Свой цвет", "Custom color")
        }
    }

    var nsColor: NSColor? {
        switch self {
        case .none: return nil
        case .blue: return .systemBlue
        case .purple: return .systemPurple
        case .pink: return .systemPink
        case .orange: return .systemOrange
        case .green: return .systemGreen
        case .custom: return nil
        }
    }

    var color: Color? {
        switch self {
        case .none: return nil
        case .blue: return .blue
        case .purple: return .purple
        case .pink: return .pink
        case .orange: return .orange
        case .green: return .green
        case .custom: return nil
        }
    }
}

extension ShapeStyle where Self == Color {
    /// Secondary text on glass: the system .secondary is too pale on a white background.
    static var glassSecondary: Color { .primary.opacity(0.62) }
}

/// A group of buttons on glass. The system handles Reduce Transparency itself.
/// Groups with the same id morph into each other when their content changes.
extension View {
    func glassGroup(_ id: String, in namespace: Namespace.ID, height: CGFloat = 40) -> some View {
        padding(.horizontal, 6)
            .frame(height: height)
            .glassEffect(.regular.interactive(), in: .capsule)
            .glassEffectID(id, in: namespace)
    }
}

enum RelativeTime {
    private struct Formatters {
        let today = DateFormatter()
        let day = DateFormatter()

        init(_ language: AppLanguage) {
            switch language {
            case .russian:
                today.locale = Locale(identifier: "ru_RU")
                today.dateFormat = "HH:mm"
                day.locale = today.locale
                day.dateFormat = "d MMM, HH:mm"
            case .english:
                // 12 or 24 hours, as set in macOS.
                var components = Locale.Components(identifier: "en_US")
                components.hourCycle = Locale.current.hourCycle
                today.locale = Locale(components: components)
                today.setLocalizedDateFormatFromTemplate("jmm")
                day.locale = today.locale
                day.setLocalizedDateFormatFromTemplate("MMMdjmm")
            }
        }
    }

    private static let russian = Formatters(.russian)
    private static let english = Formatters(.english)

    /// "Dec 21, 12:00 PM" / "21 дек., 12:00"
    static func day(_ date: Date, language: AppLanguage = .current) -> String {
        (language == .russian ? russian : english).day.string(from: date)
    }

    static func string(for date: Date, now: Date = Date(), language: AppLanguage = .current) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return Phrase("только что", "Just now").text(in: language) }
        if seconds < 3600 {
            let minutes = Int(seconds / 60)
            return Phrase("\(minutes) мин назад", "\(minutes) min ago").text(in: language)
        }
        let formatters = language == .russian ? russian : english
        let isToday = Calendar.current.isDate(date, inSameDayAs: now)
        return (isToday ? formatters.today : formatters.day).string(from: date)
    }
}

/// "5 min ago": updates once a minute while visible on screen.
struct RelativeTimeText: View {
    let date: Date
    var prefix: String?

    var body: some View {
        let language = AppLanguage.current
        TimelineView(.everyMinute) { _ in
            Text([prefix, RelativeTime.string(for: date, language: language)].compactMap { $0 }.joined(separator: " · "))
                .lineLimit(1)
        }
    }
}

/// Icon button: a comfortable click area and a name for VoiceOver.
struct IconButton: View {
    let title: String
    let symbol: String
    var help: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .frame(width: 24, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help ?? title)
        .accessibilityLabel(title)
    }
}
