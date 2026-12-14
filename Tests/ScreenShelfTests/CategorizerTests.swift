import Testing
@testable import ScreenShelf

struct CategorizerTests {
    func category(app: String? = nil, bundle: String? = nil, video: Bool = false, _ text: String = "") -> Category {
        Categorizer.categorize(CategoryInput(isVideo: video, appShort: app, bundleID: bundle, text: text))
    }

    @Test func videoAlwaysVideo() {
        #expect(category(app: "vscode", video: true, "Traceback") == .video)
    }

    @Test func codeApp() {
        #expect(category(app: "vscode", "просто текст") == .code)
    }

    @Test func telegramWithCodeIsChat() {
        #expect(category(app: "telegram", "Traceback (most recent call last) import os") == .chats)
    }

    @Test func codeByText() {
        #expect(category(app: "safari", "Traceback (most recent call last)") == .code)
    }

    @Test func translatorWordIsNotMoney() {
        #expect(category(app: "translate", "Перевод текста на английский") == .other)
        #expect(category("перевод") == .other)
    }

    @Test func transferWithAmountIsMoney() {
        #expect(category(app: "safari", "Перевод 5 000 ₸ выполнен") == .money)
    }

    @Test func kaspiBundleIsMoney() {
        #expect(category(app: "kaspi-kz", bundle: "kz.kaspi.mobile", "что угодно") == .money)
    }

    @Test func socialByText() {
        #expect(category(app: "safari", "1200 followers") == .social)
        #expect(category(app: "chrome", "У вас новые подписчики") == .social)
    }

    @Test func emptyKeywordMatchesNothing() {
        var rules = CategoryRules.default
        rules.codeWords = ["", "  "]
        let result = Categorizer.categorize(
            CategoryInput(isVideo: false, appShort: "safari", bundleID: nil, text: "hello"),
            rules: rules
        )
        #expect(result == .other)
    }

    @Test func chatAppBeatsMoneyText() {
        #expect(category(app: "whatsapp", "Оплата 2 000 ₸ перевод") == .chats)
    }
}
