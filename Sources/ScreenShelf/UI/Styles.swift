import AppKit
import SwiftUI

/// Цвет стекла полочки.
enum ShelfTint: String, CaseIterable, Identifiable {
    case none, blue, purple, pink, orange, green, custom

    /// Готовые цвета (кружки в настройках).
    static var presets: [ShelfTint] { [.none, .blue, .purple, .pink, .orange, .green] }

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: return "Без цвета"
        case .blue: return "Синий"
        case .purple: return "Фиолетовый"
        case .pink: return "Розовый"
        case .orange: return "Оранжевый"
        case .green: return "Зелёный"
        case .custom: return "Свой цвет"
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
    /// Второстепенный текст на стекле: системный .secondary на белом фоне слишком бледный.
    static var glassSecondary: Color { .primary.opacity(0.62) }
}

/// Группа кнопок на стекле. «Уменьшить прозрачность» система учитывает сама.
/// Группы с одним id перетекают друг в друга, когда меняется содержимое.
extension View {
    func glassGroup(_ id: String, in namespace: Namespace.ID) -> some View {
        padding(.horizontal, 6)
            .frame(height: 40)
            .glassEffect(.regular.interactive(), in: .capsule)
            .glassEffectID(id, in: namespace)
    }
}

enum RelativeTime {
    private static let todayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "HH:mm"
        return formatter
    }()

    private static let dayFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ru_RU")
        formatter.dateFormat = "d MMM, HH:mm"
        return formatter
    }()

    static func string(for date: Date, now: Date = Date()) -> String {
        let seconds = now.timeIntervalSince(date)
        if seconds < 60 { return "только что" }
        if seconds < 3600 { return "\(Int(seconds / 60)) мин назад" }
        if Calendar.current.isDateInToday(date) { return todayFormatter.string(from: date) }
        return dayFormatter.string(from: date)
    }
}

/// «5 мин назад» — само обновляется раз в минуту, пока видно на экране.
struct RelativeTimeText: View {
    let date: Date
    var prefix: String?

    var body: some View {
        TimelineView(.everyMinute) { _ in
            Text([prefix, RelativeTime.string(for: date)].compactMap { $0 }.joined(separator: " · "))
                .lineLimit(1)
        }
    }
}

/// Кнопка-значок: удобная зона нажатия и название для VoiceOver.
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
