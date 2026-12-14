import AppKit
import SwiftUI

extension Category {
    var tint: Color {
        switch self {
        case .video: return .purple
        case .code: return .blue
        case .chats: return .teal
        case .money: return .orange
        case .social: return .pink
        case .other: return .gray
        }
    }
}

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

/// Фон полочки: Liquid Glass с цветом и регулируемой плотностью.
struct ShelfBackground: ViewModifier {
    let cornerRadius: CGFloat
    let tint: Color?
    /// 1 — чистое стекло, 0 — непрозрачно.
    let transparency: Double
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        if reduceTransparency {
            content.background(Color(nsColor: .windowBackgroundColor), in: shape)
        } else {
            content
                .background(Color(nsColor: .windowBackgroundColor).opacity(1 - transparency), in: shape)
                .glassEffect(tint.map { Glass.regular.tint($0.opacity(0.35)) } ?? Glass.regular, in: shape)
        }
    }
}

/// Liquid Glass, а при «Уменьшить прозрачность» — обычный непрозрачный фон.
struct GlassCard: ViewModifier {
    let cornerRadius: CGFloat
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    @ViewBuilder
    func body(content: Content) -> some View {
        if reduceTransparency {
            content.background(
                Color(nsColor: .windowBackgroundColor),
                in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            )
        } else {
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        }
    }
}

extension View {
    func glassCard(cornerRadius: CGFloat) -> some View {
        modifier(GlassCard(cornerRadius: cornerRadius))
    }
}

struct CategoryBadge: View {
    let category: Category

    var body: some View {
        Text(category.rawValue)
            .font(.system(size: 10, weight: .medium))
            .foregroundStyle(category.tint)
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(category.tint.opacity(0.16), in: Capsule())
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
