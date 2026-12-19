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
