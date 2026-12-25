import Foundation
import Testing
@testable import ScreenShelf

struct NamerTests {
    let date = Date(timeIntervalSince1970: 1_765_700_000)

    func name(app: String? = "safari", _ lines: [String]) -> String {
        let ocr = lines.enumerated().map { OCRLine(text: $1, height: Double(100 - $0)) }
        return Namer.baseName(NameInput(appShort: app, lines: ocr, date: date, isVideo: false, duration: nil))
    }

    @Test func cardNumberNeverInName() {
        let n = name(["Оплата картой 4400 4301 2345 6789 успешно"])
        #expect(!n.contains("4400"))
        #expect(!n.contains("6789"))
        #expect(n.hasPrefix("safari-"))
    }

    @Test func emailAndPhoneNeverInName() {
        let n = name(["Контакт anna@example.com телефон +7 701 123 45 67 менеджер"])
        #expect(!n.contains("anna"))
        #expect(!n.contains("mail"))
        #expect(!n.contains("701"))
    }

    @Test func secretTokenNeverInName() {
        let n = name(["ключ sk-proj-abc123def456ghi789 проект настройки"])
        #expect(!n.contains("proj"))
        #expect(!n.contains("abc123"))
    }

    @Test func amountNeverInName() {
        let n = name(["Перевод 5 000 ₸ выполнен"])
        #expect(!n.contains("000"))
        #expect(n == "safari-перевод-выполнен")
    }

    @Test func stopWordsOnlyFallsBackToDate() {
        let n = name(["и в на это", "the of and"])
        #expect(n.hasPrefix("safari-20"))
    }

    @Test func headlineWordsComeFirst() {
        let lines = [
            OCRLine(text: "мелкий текст внизу", height: 0.01),
            OCRLine(text: "Ошибка миграции", height: 0.05),
        ]
        let n = Namer.baseName(NameInput(appShort: "vscode", lines: lines, date: date, isVideo: false, duration: nil))
        #expect(n.hasPrefix("vscode-ошибка-миграции"))
    }

    @Test func longNameTrimmedAtWordBoundary() {
        let words = ["невероятнодлинноеслово", "ещёоднодлинноеслово", "третьедлинноеслово", "четвёртоедлинное"]
        let n = name([words.joined(separator: " ")])
        #expect(n.count <= Namer.maxLength)
        #expect(!n.hasSuffix("-"))
        for part in n.split(separator: "-").dropFirst() {
            #expect(words.contains(String(part)))
        }
    }

    @Test func missingAppUsesFallback() {
        let n = name(app: nil, ["Заметка про проект"])
        #expect(n.hasPrefix("скрин-"))
    }

    @Test func videoName() {
        let n = Namer.baseName(NameInput(appShort: "telegram", lines: [], date: date, isVideo: true, duration: 84))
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
