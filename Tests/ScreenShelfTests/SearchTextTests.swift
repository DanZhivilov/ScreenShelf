import Foundation
import Testing
@testable import ScreenShelf

struct SearchTextTests {
    @Test func privateDataNotStored() {
        let text = Processor.searchable("Оплата картой 4400 4301 2345 6789\nmail me: test@example.com\nИтого заказ")
        #expect(text != nil)
        #expect(!(text ?? "").contains("4400"))
        #expect(!(text ?? "").contains("example.com"))
        #expect((text ?? "").contains("Итого"))
    }

    @Test func emptyTextIsNil() {
        #expect(Processor.searchable("   \n ") == nil)
    }

    @Test func longTextIsLimited() {
        let long = String(repeating: "слово ", count: 1000)
        #expect((Processor.searchable(long) ?? "").count <= 1500)
    }
}

struct RedactorTests {
    @Test func overlappingRectsMerge() {
        let rects = Redactor.merged([
            CGRect(x: 0, y: 0, width: 10, height: 10),
            CGRect(x: 5, y: 5, width: 10, height: 10),
            CGRect(x: 100, y: 100, width: 5, height: 5),
        ])
        #expect(rects.count == 2)
        #expect(rects[0] == CGRect(x: 0, y: 0, width: 15, height: 15))
    }

    @Test func sensitivePatternsCatchCardAndEmail() {
        let text = "Карта 4400 4301 2345 6789, почта a.b@mail.kz"
        let hits = Patterns.sensitive.reduce(0) { sum, regex in
            sum + regex.numberOfMatches(in: text, range: NSRange(text.startIndex..., in: text))
        }
        #expect(hits >= 2)
    }
}
