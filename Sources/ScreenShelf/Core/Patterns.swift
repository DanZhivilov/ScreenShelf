import Foundation

/// Регулярные выражения для приватности и денег.
enum Patterns {
    private static func make(_ pattern: String) -> NSRegularExpression {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    static let amount = make(#"(?:\d[\d\s.,]*\s?(?:₸|тг|тенге|\$|€|₽|руб))|(?:[\$€]\s?\d[\d\s.,]*)"#)
    static let secretPrefix = make(#"(?:sk-|ghp_|gho_|github_pat_|xox[abp]-|eyJ)\S*"#)
    static let email = make(#"[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}"#)
    static let url = make(#"(?:https?://|www\.)\S+"#)
    static let domain = make(#"\b[\w\-]+(?:\.[\w\-]+)*\.(?:com|ru|kz|org|net|io|dev|app|me|ai)\b(?:/\S*)?"#)
    static let digitRun = make(#"\+?\d(?:[\s\-()]*\d){4,}"#)
    static let longToken = make(#"[A-Z0-9_\-]{16,}"#)

    /// Что «Скрыть личное» закрывает на скрине: токены, почты, суммы, номера карт и телефонов.
    static let sensitive: [NSRegularExpression] = [secretPrefix, email, amount, digitRun, longToken]

    private static let privacyOrder: [NSRegularExpression] = [
        secretPrefix, email, url, domain, amount, digitRun, longToken,
    ]

    static func contains(_ regex: NSRegularExpression, in text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func removing(_ regex: NSRegularExpression, from text: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
    }

    /// Убирает всё, что не должно попасть в имя файла.
    static func scrubbed(_ text: String) -> String {
        privacyOrder.reduce(text) { removing($1, from: $0) }
    }
}
