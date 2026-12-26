import Foundation
import Testing
@testable import ScreenShelf

struct NamerTests {
    let date = Date(timeIntervalSince1970: 1_765_700_000)

    func name(app: String? = "safari", _ subject: ScreenSubject?, _ language: AppLanguage = .russian) -> String {
        Namer.baseName(NameInput(appShort: app, subject: subject, date: date, isVideo: false, duration: nil, language: language))
    }

    @Test func titleKeepsLettersAndShortWords() {
        #expect(name(.title("Trip to Lisbon")) == "safari-Trip-to-Lisbon")
        #expect(name(app: "vscode", .title("Namer.swift")) == "vscode-Namer.swift")
        #expect(name(app: "chrome", .title("Don’t panic: a guide")) == "chrome-Dont-panic-a-guide")
    }

    @Test func chatNames() {
        #expect(name(app: "telegram", .chat("Артём")) == "telegram-чат-Артём")
        #expect(name(app: "telegram", .chat("Design Team"), .english) == "telegram-chat-with-Design-Team")
        #expect(name(app: "telegram", .chat(nil)) == "telegram-чат")
        #expect(name(app: "telegram", .chat(nil), .english) == "telegram-chat")
        #expect(name(app: "whatsapp", .chat(nil)) == "whatsapp-переписка")
        #expect(name(app: "telegram", .group("Соседи")) == "telegram-группа-Соседи")
        #expect(name(app: "telegram", .channel("City News"), .english) == "telegram-channel-City-News")
        #expect(HistoryItem.title(fromBase: "telegram-группа-Соседи", app: "telegram", language: .russian) == "Telegram, группа Соседи")
        #expect(name(app: "telegram", .chat("🎸")) == "telegram-чат")
    }

    @Test func profileNames() {
        #expect(name(app: "telegram", .profile("Артём Иванов")) == "telegram-профиль-Артём-Иванов")
        #expect(name(app: "telegram", .profile("Anna"), .english) == "telegram-profile-Anna")
        #expect(name(app: "telegram", .profile(nil)) == "telegram-профиль")
        #expect(HistoryItem.title(fromBase: "telegram-профиль-Артём", app: "telegram", language: .russian) == "Telegram, профиль Артём")
    }

    @Test func nothingClearFallsBackToDate() {
        #expect(name(nil).contains(#/safari-\d{4}-\d{2}-\d{2}-\d{4}/#))
        #expect(name(.title("···")).hasPrefix("safari-20"))
    }

    @Test(arguments: [
        "Card 4400 4301 2345 6789", "anna@example.com", "+7 701 123 45 67", "sk-proj-abc123def456ghi789", "5 000 ₸",
    ])
    func privateDataNeverInName(text: String) {
        let clean = SubjectFinder.clean("Счёт " + text) ?? ""
        #expect(!clean.contains { $0.isNumber })
        #expect(!clean.contains("anna"))
        #expect(clean.hasPrefix("Счёт"))
    }

    @Test func longNameTrimmedAtWordBoundary() {
        let words = ["невероятнодлинноеслово", "ещёоднодлинноеслово", "третьедлинноеслово", "четвёртоедлинное"]
        let n = name(.title(words.joined(separator: " ")))
        #expect(n.count <= Namer.maxLength)
        #expect(!n.hasSuffix("-"))
        for part in n.split(separator: "-").dropFirst() {
            #expect(words.contains(String(part)))
        }
    }

    @Test func longSingleWordIsCut() {
        #expect(name(.title(String(repeating: "あ", count: 80))).count == Namer.maxLength)
    }

    @Test func missingAppUsesFallback() {
        let n = name(app: nil, .title("Заметка про проект"))
        #expect(n.hasPrefix("скрин-"))
    }

    @Test func videoName() {
        let n = Namer.baseName(NameInput(appShort: "telegram", date: date, isVideo: true, duration: 84, language: .russian))
        #expect(n.hasPrefix("запись-"))
        #expect(n.hasSuffix("-1м24с"))
        #expect(!n.contains("telegram"))
    }

    @Test func sanitizeRemovesSymbols() {
        #expect(Namer.sanitize("Hello, Мир! (test)") == "hello-мир-test")
    }

    @Test func duplicateGetsSuffix() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        FileManager.default.createFile(atPath: dir.appendingPathComponent("a.png").path, contents: Data())
        let url = FileOrganizer.uniqueURL(in: dir, base: "a", ext: "png")
        #expect(url.lastPathComponent == "a-2.png")
    }
}
