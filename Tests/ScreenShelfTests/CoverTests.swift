import AppKit
import Testing
@testable import ScreenShelf

/// "Hide Private Info" must be easy to see and impossible to undo from the saved picture.
@Suite struct CoverTests {
    private let area = CGRect(x: 40, y: 30, width: 320, height: 44)

    private func picture(_ text: String, background: CGFloat) -> CGImage {
        let context = CGContext(data: nil, width: 400, height: 104, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(srgbRed: background, green: background, blue: background, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 104))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: false)
        NSAttributedString(string: text, attributes: [
            .font: NSFont.systemFont(ofSize: 24), .foregroundColor: background > 0.5 ? NSColor.black : NSColor.white,
        ]).draw(at: CGPoint(x: 52, y: 38))
        NSGraphicsContext.restoreGraphicsState()
        return context.makeImage()!
    }

    private func covered(_ image: CGImage) -> [UInt8] {
        let document = EditDocument(annotations: [Annotation(shape: .blur(area, .cover, 1), ink: .black, width: 4)])
        let result = EditorRenderer.render(base: image, document: document, unit: 2)!.cropping(to: area)!
        let width = result.width, height = result.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        CGContext(data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
            .draw(result, in: CGRect(x: 0, y: 0, width: width, height: height))
        return bytes
    }

    /// Whatever was there, the picture is the same to the last byte.
    @Test(arguments: [0.0, 0.12, 0.5, 0.95, 1.0] as [CGFloat])
    func nothingOfTheTextRemains(background: CGFloat) {
        let empty = covered(picture("", background: background))
        #expect(covered(picture("4400 4301 2345 6789", background: background)) == empty)
        #expect(covered(picture("anna@example.com", background: background)) == empty)
    }

    @Test(arguments: [0.0, 0.12, 0.3, 0.5, 0.7, 0.95, 1.0] as [CGFloat])
    func visibleOnAnyBackground(background: CGFloat) {
        func light(_ value: Double) -> Double { value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4) }
        let bytes = covered(picture("", background: background))
        let average = Double(stride(from: 0, to: bytes.count, by: 4).reduce(0) { $0 + Int(bytes[$1]) }) / Double(bytes.count / 4) / 255
        let pair = [light(average), light(Double(background))].sorted()
        #expect((pair[1] + 0.05) / (pair[0] + 0.05) > 1.8)
    }

    /// Text recognition reads ₸ as T, Latin or Cyrillic.
    @Test(arguments: [("5 000 T", true), ("1 250 000 Т", true), ("5 000 ₸", true), ("5 000 Tests", false), ("Model 3 T", false)])
    func tengeReadAsLetter(text: String, isAmount: Bool) {
        #expect(Patterns.contains(Patterns.amount, in: text) == isAmount)
    }
}
