import Foundation

/// Все правила категорий в одном месте, в виде данных.
struct CategoryRules: Codable, Equatable, Sendable {
    var codeApps: [String]
    var chatApps: [String]
    var socialApps: [String]
    var moneyBundleHints: [String]
    var codeWords: [String]
    var moneyWords: [String]
    var socialWords: [String]

    static let `default` = CategoryRules(
        codeApps: ["xcode", "vscode", "cursor", "terminal", "iterm", "warp", "pycharm"],
        chatApps: ["telegram", "whatsapp", "messages", "discord", "slack"],
        socialApps: ["instagram", "tiktok", "youtube"],
        moneyBundleHints: ["kaspi", "halyk"],
        codeWords: ["traceback", "error:", "exception", "def ", "function ", "import ", "const ", "npm ", "pip "],
        moneyWords: ["оплата", "перевод", "чек", "баланс", "kaspi"],
        socialWords: ["instagram", "tiktok", "youtube", "подписчик", "followers"]
    )

    private static let key = "categoryRules"

    static func load() -> CategoryRules {
        guard let data = UserDefaults.standard.data(forKey: key),
              let rules = try? JSONDecoder().decode(CategoryRules.self, from: data) else {
            return .default
        }
        return rules
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.key)
        }
    }
}
