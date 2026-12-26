import Foundation

/// Regular expressions for privacy and money.
enum Patterns {
    private static func make(_ pattern: String) -> NSRegularExpression {
        // swiftlint:disable:next force_try
        try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive])
    }

    /// \p{Sc} is any currency sign. Text recognition reads ₸ as the letter T: "5 000 T".
    /// A number before the sign goes too: in "2 £450" it isn't clear which one is the amount.
    static let amount = make(#"(?:(?:\d[\d\s.,]*)?\p{Sc}\s?[-−–]?\s?\d[\d\s.,]*)|(?:\d[\d\s.,]*\s?(?:\p{Sc}|тг|тенге|руб))|(?:\d{1,3}(?:[\s.,]\d{3})+\s?[TТ](?!\w))|"# + misreadAmount)
    /// Text recognition doesn't know ¥, ₹, ₪, ₱, ₦ and ₸, and gives a dot or a letter right before the number.
    /// Only for numbers written like money: "·12,000" or "D80.50".
    private static let misreadAmount = #"(?:(?<![\w.,·#])(?-i:[·•#DNPTWТ])(?:\d{1,3}(?:[\s.,]\d{3})+(?:[.,]\d{2})?|\d+[.,]\d{2})(?![\d\w]))"#
    static let secretPrefix = make(#"(?:sk-|ghp_|gho_|github_pat_|xox[abp]-|eyJ)\S*"#)
    static let email = make(#"[A-Z0-9._%+\-]+@[A-Z0-9.\-]+\.[A-Z]{2,}"#)
    static let url = make(#"(?:https?://|www\.)\S+"#)
    static let domain = make(#"\b[\w\-]+(?:\.[\w\-]+)*\.(?:com|ru|kz|org|net|io|dev|app|me|ai)\b(?:/\S*)?"#)
    static let digitRun = make(#"\+?\d(?:[\s\-()]*\d){4,}"#)
    static let longToken = make(#"[A-Z0-9_\-]{16,}"#)

    /// What "Hide Private Info" covers: tokens, emails, amounts, card and phone numbers.
    static let sensitive: [NSRegularExpression] = [secretPrefix, email, amount, digitRun, longToken]

    private static let privacyOrder: [NSRegularExpression] = [
        secretPrefix, email, url, domain, amount, digitRun, longToken,
    ]

    /// For titles, where long words and file names are normal: a token has digits in it.
    private static let mixedToken = make(#"(?=[A-Z_\-]*\d)[A-Z0-9_\-]{16,}"#)

    static func scrubbedTitle(_ text: String) -> String {
        [secretPrefix, email, url, amount, digitRun, mixedToken].reduce(text) { removing($1, from: $0) }
    }

    static func contains(_ regex: NSRegularExpression, in text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func removing(_ regex: NSRegularExpression, from text: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
    }

    /// Removes everything that must not end up in a file name.
    static func scrubbed(_ text: String) -> String {
        privacyOrder.reduce(text) { removing($1, from: $0) }
    }
}
