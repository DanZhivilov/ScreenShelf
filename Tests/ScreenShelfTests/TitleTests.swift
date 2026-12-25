import Foundation
import Testing
@testable import ScreenShelf

@Suite struct TitleTests {
    @Test(arguments: [
        ("safari-checkout-failed", "safari", "Checkout failed"),
        ("vscode-django-migrations-ошибка", "vscode", "Django migrations ошибка"),
        // Renamed by hand: nothing is taken away.
        ("vscode-django", nil, "Vscode django"),
        ("safarino-map", "safari", "Safarino map"),
        ("отчёт-10-12", nil, "Отчёт 10-12"),
        ("а-б-в", nil, "А б в"),
        ("Снимок экрана", nil, "Снимок экрана"),
    ] as [(String, String?, String)])
    func readable(base: String, app: String?, title: String) {
        #expect(HistoryItem.title(fromBase: base, app: app, language: .english) == title)
    }

    /// Screenshots without text differ by app, date and time.
    @Test func namesWithoutTextShowDate() {
        func title(_ base: String, _ app: String?, _ language: AppLanguage = .english) -> String {
            HistoryItem.title(fromBase: base, app: app, language: language)
        }
        let first = title("vscode-2026-12-14-1937", "vscode")
        #expect(first.hasPrefix("VS Code, "))
        #expect(first.contains("14") && first.contains("37"))
        #expect(first != title("vscode-2026-12-14-1938", "vscode"))
        #expect(first != title("vscode-2026-12-15-1937", "vscode"))
        #expect(title("vscode-2026-12-14-1937-2", "vscode") == first + " (2)")
        #expect(title("запись-2026-12-21-1940-1м24с", nil, .russian).hasPrefix("Запись, 21"))
        #expect(title("recording-2026-12-21-1940-1m24s", nil).hasPrefix("Recording, "))
    }

    @Test func appIsOnTheSecondLineOnlyOnce() {
        func item(_ name: String, app: String?) -> HistoryItem {
            HistoryItem(originalName: "a.png", currentURL: URL(fileURLWithPath: "/tmp/\(name).png"),
                        category: .other, app: app, date: Date(), isVideo: false)
        }
        #expect(item("safari-checkout-failed", app: "safari").appTitle == "Safari")
        #expect(item("safari-2026-12-14-1937", app: "safari").appTitle == nil)
        #expect(item("safari-checkout-failed", app: nil).appTitle == nil)
        #expect(AppNames.title("google-chrome") == "Google Chrome")
    }

    @Test func chatsNameTheApp() {
        func title(_ base: String, _ app: String) -> String { HistoryItem.title(fromBase: base, app: app, language: .russian) }
        #expect(title("telegram-чат-Артём", "telegram") == "Telegram, чат Артём")
        #expect(title("telegram-чат-Артём-2", "telegram") == "Telegram, чат Артём 2")
        #expect(title("telegram-переписка", "telegram") == "Telegram, переписка")
        #expect(title("whatsapp-chat-with-Design-Team", "whatsapp") == "WhatsApp, chat with Design Team")
        // Only messengers have chats.
        #expect(title("safari-чат-поддержки", "safari") == "Чат поддержки")
        #expect(title("safari-iPhone-tips", "safari") == "iPhone tips")
        #expect(title("vscode-cart.ts", "vscode") == "cart.ts")
    }

    @Test func manualNameCannotHideTheFile() {
        #expect(Namer.cleanManual("..secret") == "secret")
        #expect(Namer.cleanManual("...") == "")
    }
}
