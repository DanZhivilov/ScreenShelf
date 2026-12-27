import CoreGraphics
import Testing
@testable import ScreenShelf

/// A number with wide gaps comes from text recognition in pieces: "4400", "1234", "5678", "9010".
@Suite struct SplitNumberTests {
    private func found(_ lines: [TestPicture.Line], width: Int = 1600, height: Int = 500) async throws -> [CGRect] {
        try await Redactor.privatePlaces(in: TestPicture.draw(width, height, lines), pixelSize: CGSize(width: width, height: height)).map(\.area)
    }

    private func row(_ texts: [String], step: CGFloat, size: CGFloat = 48, y: CGFloat = 200) -> [TestPicture.Line] {
        texts.enumerated().map { .init(text: $1, x: 60 + CGFloat($0) * step, y: y, size: size) }
    }

    @Test(arguments: [180, 240, 300] as [CGFloat])
    func cardWithWideGaps(step: CGFloat) async throws {
        let places = try await found(row(["4400", "1234", "5678", "9010"], step: step))
        #expect(places.count == 1)
        // From the first digit to the last one.
        #expect((places.first?.minX ?? 999) < 64 && (places.first?.maxX ?? 0) > 60 + step * 3 + 100)
    }

    @Test(arguments: [
        ["4400 1234", "5678 9010"], ["Card 4400", "1234", "5678", "9010"], ["3782", "822463", "10005"],
        ["+7", "777", "123", "45", "67"],
    ])
    func otherPieces(texts: [String]) async throws {
        let step: CGFloat = texts[0].hasPrefix("+") ? 120 : texts.count == 2 ? 420 : 300
        let places = try await found(row(texts, step: step))
        #expect(places.count == 1, "\(places)")
        #expect((places.first?.maxX ?? 0) > 60 + step * CGFloat(texts.count - 1) + 40)
    }

    /// Two cards one above another are two places.
    @Test func rowsAreSeparate() async throws {
        let places = try await found(row(["4400", "1234", "5678", "9010"], step: 260, y: 60) + row(["5100", "1234", "5678", "9011"], step: 260, y: 300))
        #expect(places.count == 2)
    }

    @Test(arguments: [
        ["2023", "2024", "2025", "2026"], ["4500", "3200", "2850", "5100"], ["12.05", "13.05", "14.05", "15.05"],
        ["2.14.2", "2.14.1", "2.13", "2.12"], ["10:30", "11:45", "12:00", "13:15"], ["1200", "35", "4", "18"],
    ])
    func columnsOfATable(texts: [String]) async throws {
        #expect(try await found(row(texts, step: 260)).isEmpty)
    }

    /// One digit in each of the four lines must not become a number together.
    @Test func farAwayPieces() async throws {
        let lines: [TestPicture.Line] = [
            .init(text: "4400", x: 40, y: 40, size: 40), .init(text: "1234", x: 1400, y: 40, size: 40),
            .init(text: "5678", x: 40, y: 380, size: 40), .init(text: "9010", x: 1400, y: 380, size: 40),
        ]
        #expect(try await found(lines).isEmpty)
    }
}
