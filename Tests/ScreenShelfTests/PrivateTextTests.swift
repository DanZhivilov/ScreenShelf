import CoreGraphics
import Foundation
import Testing
@testable import ScreenShelf

/// What Hide Private Info finds in a line of text, and what it leaves alone.
@Suite struct PrivateTextTests {
    private func hidden(_ text: String) -> [String] { Patterns.privateRanges(in: text).map { String(text[$0]) } }

    static let numbers = [
        "8.777.123.45.67", "+1 415.555.0132", "415.555.0132", "+7.777.123.45.67", "06.12.34.56.78",
        "8 (777) 123–45–67", "8 777 123‑45‑67", "+7 777 123—45—67", "8\u{00A0}777\u{00A0}123\u{00A0}45\u{00A0}67",
        "+7 777 123 45 67", "87771234567", "8(777)1234567", "+77771234567", "123-45-67", "555-0132", "(415) 555-0132", "+44 20 7946 0958",
        "4400.1234.5678.9010", "4400 1234 5678 9010", "4400-1234-5678-9010", "4400–1234–5678–9010", "4400123456789010", "3782 822463 10005",
        "40817810099910004312",
    ]
    static let words = [
        "анна@почта.рф", "Анна.Смирнова@пример.рус", "anna@mail.ru", "a.b+c@mail.example.com", "anna@почта.рф",
        "wJalrXUtnFEMI/K7MDENG", "wJalrXUtnFEMI/K7MDENG/bPxRfiCYEXAMPLEKEY", "aB3+dE5fG7hI9jK1lM==", "ghp_abc123DEF456", "0123456789abcdef0123",
        "550e8400-e29b-41d4-a716-446655440000",
    ]

    @Test(arguments: numbers + words)
    func isHidden(text: String) {
        for line in [text, "Data: \(text)", "\(text), 14:30", "Data \(text)."] {
            // The whole of it, in one or more parts.
            let places = Patterns.privateRanges(in: line)
            let rest = String(line.indices.filter { index in !places.contains { $0.contains(index) } }.map { line[$0] })
            #expect(!hidden(line).isEmpty, "\(line)")
            #expect(!rest.contains(text.suffix(4)) && !rest.contains(text.prefix(4)), "\(line) → \(rest)")
        }
        #expect(!(Processor.searchable("Order \(text) sent") ?? "").contains(text.suffix(4)), "search")
        #expect(!Patterns.scrubbedTitle("Order \(text) sent").contains(text.suffix(4)), "file name")
    }

    @Test(arguments: [
        // Dates and time.
        "26.12.2026", "2026-12-26", "26/12/2026", "12/26/2026", "26.12.26", "26-12-26", "26 декабря 2026", "14:30", "14:30:55", "2026-12-26 14:30:55",
        "26.12.2026 14:30 – 27.12.2026 15:00", "2026-12-26T14:30:55", "2025-2026", "2025–2026", "2023 2024 2025 2026", "12.12.2026-15.12.2026",
        "14 15 16 17 18 19 20", "figma-2026-12-24-1509",
        // Versions and addresses.
        "2.14.2", "v2.14.2 (22)", "26.1.0.1234", "Chrome 124.0.6367.207", "10.15.7", "192.168.100.200", "255.255.255.255", "10.0.0.1:8080", "127.0.0.1",
        // Prices without a sign and other amounts of things.
        "1,250.00", "12 000", "1 250 000", "12.500.000", "999.99", "1920×1080", "50%", "3.14159",
        // Orders.
        "10482", "№ 1048576", "Order #123456789", "Заказ №4821-7730", "Номер заказа: 4501234567", "Order number 112-1234567-1234567",
        "ORD-2026-00012345", "INV-000123456", "Invoice 2026-000123-45", "Артикул 1234567890",
        // Paths.
        "Projects/ScreenShelf/Core2/File", "/Users/test/Desktop/Shot1", "https://example.com/News/2026/12/26",
    ])
    func isLeftAlone(text: String) {
        for line in [text, "Text \(text)", "\(text), text"] {
            #expect(hidden(line).isEmpty, "\(line)")
        }
    }

    /// Next to such numbers a phone is still a phone.
    @Test func neighborsDoNotHelp() {
        for line in ["26.12.2026 8 777 123 45 67", "Order 5 8.777.123.45.67", "Заказ №1048 тел 87771234567", "192.168.1.1 +7 777 123 45 67",
                     "Заказ 87771234567", "8 (727) 12-10-24", "Order 4111111111111111", "12:30 8.777.123.45.67 2026"] {
            #expect(!hidden(line).isEmpty, "\(line)")
        }
        #expect(hidden("Код: 481205") == ["481205"])
    }

    /// Through text recognition, as on a real screenshot.
    @Test func onAPicture() async throws {
        let size = CGSize(width: 1200, height: 900)
        func count(_ texts: [String]) async throws -> Int {
            let lines = texts.enumerated().map { TestPicture.Line(text: $1, x: 60, y: 40 + CGFloat($0) * 140) }
            return try await Redactor.sensitiveRects(in: TestPicture.draw(1200, 900, lines), pixelSize: size).count
        }
        #expect(try await count(["Phone 8.777.123.45.67", "Phone +1 415.555.0132", "Card 4400.1234.5678.9010", "Phone 8 (777) 123–45–67",
                                 "Key wJalrXUtnFEMI/K7MDENG", "anna@mail.ru"]) == 6)
        #expect(try await count(["Date 26.12.2026 14:30", "Version 2.14.2", "Server 192.168.100.200", "Order No. 1048576", "Price 1 250 000",
                                 "Build 124.0.6367.207"]) == 0)
    }
}
