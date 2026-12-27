import CoreGraphics
import Foundation
import Testing
@testable import ScreenShelf

/// Codes of 5–9 digits are private only next to a word like "code" or "пароль".
@Suite struct ShortCodeTests {
    private func hidden(_ text: String) -> [String] { Patterns.privateRanges(in: text).map { String(text[$0]) } }

    @Test(arguments: ["481205", "48120", "4812057", "481205739", "123 456", "123-456", "123–456", "G-123456"])
    func besideAWord(code: String) {
        let digits = code.replacing("G-", with: "")
        for line in [
            "Код: \(code)", "Код подтверждения: \(code)", "\(code) — ваш код подтверждения", "Никому не говорите код \(code)", "\(code) - пароль для входа",
            "Ваш пин для карты \(code)", "Код для получения заказа: \(code)", "Для подтверждения введите \(code)", "Код подтверждения заказа: \(code)",
            "Растау коды: \(code)", "\(code) – растау коды", "Құпия сөз: \(code)", "Құпиясөз \(code)", "\(code) сіздің құпия сөзіңіз", "Сіздің кодыңыз \(code)",
            "\(code) is your verification code", "Your code is \(code)", "Your OTP for login is \(code)", "\(code) is your one-time passcode", "PIN \(code)", "Купия сез: \(code)",
            "Use \(code) for verification.", "Order 1048576, code \(code)",
        ] {
            #expect(hidden(line).contains { $0.contains(digits) }, "\(line) → \(hidden(line))")
            #expect(!hidden(line).contains { $0.contains("1048576") }, "\(line)")
        }
    }

    @Test(arguments: [
        "481205", "123 456", "123-456", "G-123456", "Users 481205",
        "Код заказа 1048576", "Код товара: 1234567", "Заказ №1048576, код придёт позже", "Order #1048576. Your code will arrive soon", "Error code: see build 1234567",
        "Код придёт 26.12.2026", "Код придёт 20261226", "Код от 26-12-26", "Code sent 2026-12-26 14:30:55", "Passcode for 2025-2026",
        "Password for version 2.14.2", "Code 3.14159", "Verification of build 1234567", "Код и 250 000 пользователей", "Кодекс 481205", "Пинск 481205",
        "Open source code, 1 250 000 stars", "Подтверждение заказа 1048576", "ORD-1048576 and a code", "Pull request #481205: verification",
    ])
    func isLeftAlone(line: String) { #expect(hidden(line).isEmpty, "\(hidden(line))") }

    @Test(arguments: ["900101300123", "900101 300123", "900 101 300 123", "900101-300123"])
    func personalNumber(number: String) {
        for line in [number, "ИИН \(number)", "ИИН: \(number)", "ИИН-\(number)", "ЖСН \(number)", "БИН \(number)", "IIN \(number)", "ИИН заказчика: \(number)",
                     "\(number) — ИИН"] {
            #expect(hidden(line) == [number], "\(line) → \(hidden(line))")
        }
    }

    @Test(arguments: ["KZ86125KZT5004100100", "KZ86 125K ZT50 0410 0100", "KZ86-125K-ZT50-0410-0100", "KZ86 125 KZT 5004100100", "DE89 3704 0044 0532 0130 00",
                      "GB29 NWBK 6016 1331 9268 19", "gb29 nwbk 6016 1331 9268 19"])
    func iban(number: String) {
        for line in [number, "IBAN \(number)", "Счёт: \(number), Анна", "\(number) Kaspi Bank", "ИИК \(number)."] {
            let places = Patterns.privateRanges(in: line)
            let rest = String(line.indices.filter { index in !places.contains { $0.contains(index) } }.map { line[$0] })
            #expect(!rest.contains { $0.isNumber } && !rest.localizedCaseInsensitiveContains("nwbk"), "\(line) → \(rest)")
            #expect(!rest.localizedCaseInsensitiveContains("kz") && (!line.contains("Анна") || rest.contains("Анна")), "\(line) → \(rest)")
            #expect(!Patterns.scrubbedTitle(line).contains { $0.isNumber } && !Patterns.scrubbed(line).contains { $0.isNumber }, "\(line)")
        }
    }

    // MARK: On a picture

    private func found(_ lines: [TestPicture.Line], _ width: Int = 1200, _ height: Int = 500) async throws -> [String] {
        try await Redactor.privatePlaces(in: TestPicture.draw(width, height, lines), pixelSize: CGSize(width: width, height: height)).flatMap(\.texts)
    }

    @Test(arguments: [("Код подтверждения", "481205"), ("Растау коды", "481 205"), ("Құпия сөз", "481-205"), ("Verification code", "G-481205"),
                      ("Enter the passcode", "48120573")])
    func onTheNextLine(word: String, code: String) async throws {
        let digits = { (text: String) in text.filter(\.isNumber) }
        for (first, second) in [(word, code), (code, word)] {
            let texts = try await found([.init(text: first, x: 60, y: 60), .init(text: second, x: 60, y: 130)])
            #expect(texts.contains { digits($0) == digits(code) }, "\(first) / \(second) → \(texts)")
        }
        // A large code in the middle, under a small label.
        let large = try await found([.init(text: word, x: 380, y: 60, size: 30), .init(text: code, x: 330, y: 125, size: 90)])
        #expect(large.contains { digits($0) == digits(code) }, "\(word), large → \(large)")
        // The label is far to the left of the code.
        let row = try await found([.init(text: word, x: 60, y: 100), .init(text: code, x: 900, y: 100)])
        #expect(row.contains { digits($0) == digits(code) }, "\(word), a row → \(row)")
    }

    @Test func otherLinesStay() async throws {
        #expect(try await found([.init(text: "Users", x: 60, y: 60), .init(text: "481205", x: 60, y: 130)]).isEmpty)
        #expect(try await found([.init(text: "Order", x: 60, y: 60), .init(text: "1048576", x: 60, y: 130),
                                 .init(text: "Your code will arrive soon", x: 60, y: 200)]).isEmpty)
        #expect(try await found([.init(text: "Your code", x: 60, y: 60), .init(text: "Total users", x: 60, y: 200), .init(text: "481205", x: 60, y: 340)]).isEmpty)
        #expect(try await found([.init(text: "Your code", x: 60, y: 60), .init(text: "Version 2.14.2", x: 60, y: 130)]).isEmpty)
    }

    @Test func ibanAndPersonalNumber() async throws {
        let texts = try await found([.init(text: "KZ86 125K ZT50 0410 0100", x: 60, y: 60), .init(text: "900101300123", x: 60, y: 200)])
        #expect(texts.contains("KZ86 125K ZT50 0410 0100") && texts.contains("900101300123"), "\(texts)")
    }
}
