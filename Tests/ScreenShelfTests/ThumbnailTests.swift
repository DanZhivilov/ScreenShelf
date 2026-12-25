import AppKit
import Testing
@testable import ScreenShelf

struct ThumbnailTests {
    @Test func previewStartsAtTheTopLeft() {
        let tall = Thumbnailer.coverRect(image: CGSize(width: 152, height: 900), box: Thumbnailer.shelfBox)
        #expect(tall == CGRect(x: 0, y: 0, width: 152, height: 100))
        let wide = Thumbnailer.coverRect(image: CGSize(width: 900, height: 100), box: Thumbnailer.shelfBox)
        #expect(wide == CGRect(x: 0, y: 0, width: 152, height: 100))
    }

    /// A long page: red heading on top, blue below. The preview shows the heading and stays small.
    @Test func headingOfALongPageIsVisible() throws {
        let context = try #require(CGContext(
            data: nil, width: 1000, height: 6000, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1000, height: 6000))
        context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 5700, width: 1000, height: 300))
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).png")
        defer { try? FileManager.default.removeItem(at: url) }
        let page = NSBitmapImageRep(cgImage: try #require(context.makeImage()))
        try #require(page.representation(using: .png, properties: [:])).write(to: url)

        let preview = try #require(Thumbnailer.cover(url: url, box: Thumbnailer.shelfBox))
        #expect(abs(preview.width - 152) <= 1 && abs(preview.height - 100) <= 1)
        let top = try #require(NSBitmapImageRep(cgImage: preview).colorAt(x: 76, y: 5)?.usingColorSpace(.sRGB))
        #expect(top.redComponent > 0.8 && top.blueComponent < 0.2)
    }
}
