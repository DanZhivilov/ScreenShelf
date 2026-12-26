import AppKit
import Foundation
import Testing
@testable import ScreenShelf

/// "Hide Private Info" and names: amounts in any currency.
@Suite struct AmountTests {
    private func hidden(_ text: String) -> [String] {
        Patterns.amount.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap {
            Range($0.range, in: text).map { String(text[$0]).trimmingCharacters(in: .whitespaces) }
        }
    }

    @Test(arguments: ["£450.00", "£ 1,250", "$20", "€99,90", "¥12 000", "₹1,00,000", "₩35,000", "₺750", "₴1200", "₽500", "₸5 000",
                      "₪80", "₫250.000", "₱999", "₦4,500", "฿300", "₿0.05", "¥3,000", "￥3,000", "£-450.00", "$ −20",
                      "450 £", "12 000 ¥", "99,90 €", "5 000 ₸", "500 руб", "750 ₺"])
    func wholeAmount(text: String) {
        #expect(hidden("Total \(text)") == [text])
    }

    /// A quantity and a price in one row.
    @Test func numbersOnBothSidesOfTheSign() {
        #expect(hidden("Tea 2 £450.00") == ["2 £450.00"])
        #expect(hidden("Tea 450 £ 2") == ["450 £ 2"])
        #expect(hidden("£20 – £35") == ["£20", "£35"])
    }

    /// How text recognition reads the signs it doesn't know: ¥ ₹ ₪ ₱ ₦ ₸.
    @Test(arguments: ["·12,000", "·1,250.00", "D80.50", "N80.50", "P999.00", "#4,500", "T5 000", "W35,000"])
    func misreadSign(text: String) {
        #expect(hidden("Total: \(text)") == [text])
    }

    @Test(arguments: ["Chapter 12", "£ sign", "50%", "x^2 + 3", "Room 450", "iPhone 17", "News · 1,204 views", "macOS 26.1",
                      "v2.14", "P500", "#450", "GT5 000", "D-Day 1944", "2026.12.26"])
    func notAnAmount(text: String) {
        #expect(hidden(text).isEmpty)
    }

    @Test func amountsStayOutOfNames() {
        #expect(SubjectFinder.clean("Invoice £450.00") == "Invoice")
        #expect(SubjectFinder.clean("Invoice ₹1,00,000") == "Invoice")
    }

    /// Through text recognition, as on a real screenshot. The whole amount is covered.
    /// One after another: many recognitions at once can block each other.
    @Test func coveredOnAPicture() throws {
        for amount in ["£450.00", "¥12,000", "€1,250.00", "₹1,250.00", "₩35,000", "₪80.50", "₱999.00", "₦4,500", "₸5 000", "₺750"] {
            let bitmap = try #require(NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 900, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ))
            let font: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 40), .foregroundColor: NSColor.black]
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
            NSColor.white.setFill()
            NSRect(x: 0, y: 0, width: 900, height: 200).fill()
            ("Total: \(amount)" as NSString).draw(at: NSPoint(x: 60, y: 80), withAttributes: font)
            NSGraphicsContext.restoreGraphicsState()
            let rects = Redactor.sensitiveRects(in: try #require(bitmap.cgImage), pixelSize: CGSize(width: 900, height: 200))
            #expect(rects.count == 1, "\(amount)")
            #expect((rects.first?.width ?? 0) > (amount as NSString).size(withAttributes: font).width * 0.85, "\(amount)")
        }
    }
}
