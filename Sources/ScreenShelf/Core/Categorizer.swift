import Foundation

struct CategoryInput {
    var isVideo: Bool
    var appShort: String?
    var bundleID: String?
    var text: String
}

enum Categorizer {
    /// Strict order: video → app → text → other.
    static func categorize(_ input: CategoryInput, rules: CategoryRules = .default) -> Category {
        if input.isVideo { return .video }

        if let app = input.appShort?.lowercased() {
            if rules.codeApps.contains(app) { return .code }
            if rules.chatApps.contains(app) { return .chats }
            if rules.socialApps.contains(app) { return .social }
        }
        if let bundle = input.bundleID?.lowercased(),
           rules.moneyBundleHints.contains(where: { !$0.isEmpty && bundle.contains($0.lowercased()) }) {
            return .money
        }

        let text = input.text.lowercased()
        if matches(text, rules.codeWords) { return .code }
        // The Russian word "перевод" alone doesn't mean money (it is also "translation"). An amount is required too.
        if Patterns.contains(Patterns.amount, in: input.text), matches(text, rules.moneyWords) { return .money }
        if matches(text, rules.socialWords) { return .social }
        return .other
    }

    private static func matches(_ text: String, _ words: [String]) -> Bool {
        words.contains { word in
            let w = word.lowercased()
            return !w.trimmingCharacters(in: .whitespaces).isEmpty && text.contains(w)
        }
    }
}
