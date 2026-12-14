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
