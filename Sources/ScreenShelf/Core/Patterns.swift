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
    static let email = make(#"[\p{L}\p{N}._%+\-]+@[\p{L}\p{N}.\-]+\.\p{L}{2,}"#)
    static let url = make(#"(?:https?://|www\.)\S+"#)
    static let domain = make(#"\b[\w\-]+(?:\.[\w\-]+)*\.(?:com|ru|kz|org|net|io|dev|app|me|ai)\b(?:/\S*)?"#)
    static let digitRun = make(#"\+?\d(?:[\s\-()]*\d){4,}"#)
    static let longToken = make(#"[A-Z0-9_\-]{16,}"#)

    /// The same without numbers (see PrivateNumbers) and names like ORD-2026-00012345 or figma-2026-12-24-1509.
    private static let token = make(#"(?<![A-Z0-9_\-])(?![A-Z]{1,12}(?:[_\-]\d{1,12})+(?![A-Z0-9_\-]))(?=[0-9_\-]*[A-Z])[A-Z0-9_\-]{16,}"#)
    /// Keys with signs that are common in paths too (see isKey).
    private static let keyWithSigns = make(#"(?<![\w/+.@\-])[A-Z0-9+/_\-]{16,}={0,2}(?![\w/+=]|\.\w)"#)

    /// What "Hide Private Info" covers: tokens, emails, amounts, card and phone numbers.
    static func privateRanges(in text: String) -> [Range<String.Index>] {
        let whole = NSRange(text.startIndex..., in: text)
        return [secretPrefix, email, amount, token].flatMap { regex in
            regex.matches(in: text, range: whole).compactMap { Range($0.range, in: text) }
        } + keys(in: text) + PrivateNumbers.ranges(in: text)
    }

    private static func keys(in text: String) -> [Range<String.Index>] {
        keyWithSigns.matches(in: text, range: NSRange(text.startIndex..., in: text))
            .compactMap { Range($0.range, in: text) }.filter { isKey(text[$0]) }
    }

    /// Letters and digits of a key are mixed at random, and a path is made of words: Core/PrivateNumbers2.
    private static func isKey(_ text: Substring) -> Bool {
        guard text.contains(where: \.isUppercase), text.contains(where: \.isLowercase), text.contains(where: \.isNumber) else { return false }
        let words = text.matches(of: #/[A-Z]?[a-z]+|[A-Z]+|[0-9]+/#)
        return words.reduce(0) { $0 + $1.output.count } < words.count * 7 / 2
    }

    /// Tokens go before numbers: a number may be a part of a token.
    private static func scrub(_ text: String, _ first: [NSRegularExpression]) -> String {
        let withoutKeys = removing(keys(in: text), from: removing(PrivateNumbers.ibans(in: text), from: text))
        let withoutTokens = first.reduce(withoutKeys) { removing($1, from: $0) }
        return removing(digitRun, from: removing(PrivateNumbers.ranges(in: withoutTokens), from: withoutTokens))
    }

    private static func removing(_ ranges: [Range<String.Index>], from text: String) -> String {
        // From the end, so that the places before stay valid.
        ranges.sorted { $0.lowerBound > $1.lowerBound }.reduce(into: text) { $0.replaceSubrange($1, with: " ") }
    }

    /// For titles, where long words and file names are normal: a token has digits in it.
    private static let mixedToken = make(#"(?=[A-Z_\-]*\d)[A-Z0-9_\-]{16,}"#)

    static func scrubbedTitle(_ text: String) -> String {
        scrub(text, [secretPrefix, email, url, amount, mixedToken])
    }

    static func contains(_ regex: NSRegularExpression, in text: String) -> Bool {
        regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil
    }

    static func removing(_ regex: NSRegularExpression, from text: String) -> String {
        regex.stringByReplacingMatches(in: text, range: NSRange(text.startIndex..., in: text), withTemplate: " ")
    }

    /// Removes everything that must not end up in a file name.
    static func scrubbed(_ text: String) -> String {
        scrub(text, [secretPrefix, email, url, domain, amount, longToken])
    }
}
