import CoreGraphics
import Foundation
import ImageIO

/// Finds the main window of a screenshot and what is open in it.
enum ScreenReader {
    struct Result: Equatable, Sendable {
        var app: AppInfo?
        var subject: ScreenSubject?
    }

    /// The top of a window with its title, tabs and the name of a chat, in points.
    private static let headerHeight: CGFloat = 130
    private static let profileHeight: CGFloat = 230

    static func read(_ url: URL, lines: [OCRLine], windows: [ScreenWindow], frontApp: AppInfo?) async -> Result {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Double,
              let height = info[kCGImagePropertyPixelHeight] as? Double, width > 0, height > 0
        else { return Result(app: frontApp) }

        guard let area = CaptureArea.read(url) else {
            // Where it was taken is unknown, so only the picture itself counts.
            let dpi = (info[kCGImagePropertyDPIWidth] as? Double) ?? 72
            let size = CGSize(width: width / max(1, dpi / 72), height: height / max(1, dpi / 72))
            var window = WindowText(lines: place(lines, in: CGRect(origin: .zero, size: size)),
                                    width: size.width, height: size.height, showsTop: false)
            if frontApp?.short == "telegram" {
                window.visible = CGRect(origin: .zero, size: size)
                window.color = colors(url, frame: CGRect(origin: .zero, size: size), origin: .zero)
            }
            return Result(app: frontApp, subject: SubjectFinder.subject(app: frontApp?.short, in: window))
        }
        guard let main = MainWindow.find(in: area, windows: windows, frontApp: frontApp) else {
            return Result(app: frontApp)
        }

        // A picture of one window has a shadow around it, so it is larger than its area.
        let frame = imageFrame(area: area, pixels: CGSize(width: width, height: height))
        let all = place(lines, in: frame)
        let visible = main.bounds.intersection(area.rect)
        let showsTop = visible.minY - main.bounds.minY < 12
        var own = all.filter { line in
            let center = CGPoint(x: line.frame.midX, y: line.frame.midY)
            return visible.contains(center) && !main.covers.contains { $0.contains(center) }
        }

        var isActiveTab: (@Sendable (CGRect) -> Bool)?
        let isTelegram = main.app.short == "telegram"
        // No text at all: a photo, or Low Power Mode, where reading is off.
        if showsTop || isTelegram, !lines.isEmpty {
            // The name in a Telegram profile is lower, under the picture.
            let height = isTelegram ? profileHeight : headerHeight
            let strip = CGRect(x: visible.minX, y: visible.minY, width: visible.width, height: min(height, visible.height))
            if let image = crop(source, strip, frame: frame, pixelWidth: width) {
                let header = place(await OCRService.recognizeHeader(image), in: strip).filter { line in
                    !main.covers.contains { $0.contains(CGPoint(x: line.frame.midX, y: line.frame.midY)) }
                }
                // Both readings see the header. The sharper one wins, the rough one fills the gaps.
                own = header + own.filter { rough in
                    !header.contains { $0.frame.insetBy(dx: 0, dy: -2).intersects(rough.frame) }
                }
                let pixels = PixelSampler(image)
                let origin = main.bounds.origin
                isActiveTab = { tab in
                    let screen = tab.offsetBy(dx: origin.x - strip.minX, dy: origin.y - strip.minY)
                    let scale = CGFloat(image.width) / strip.width
                    let left = screen.minX - 3
                    return pixels.same(CGPoint(x: left * scale, y: screen.midY * scale),
                                       CGPoint(x: left * scale, y: (screen.midY + 21) * scale))
                }
            }
        }
        var window = WindowText(
            lines: own.map { WindowText.Line(text: $0.text, frame: $0.frame.offsetBy(dx: -main.bounds.minX, dy: -main.bounds.minY)) },
            width: main.bounds.width, height: main.bounds.height, showsTop: showsTop, isActiveTab: isActiveTab
        )
        if isTelegram, !lines.isEmpty {
            window.visible = visible.offsetBy(dx: -main.bounds.minX, dy: -main.bounds.minY)
            window.color = colors(url, frame: frame, origin: main.bounds.origin)
        }
        return Result(app: main.app, subject: SubjectFinder.subject(app: main.app.short, in: window))
    }

    /// Colors of the picture by points of the window, from a small copy.
    private static func colors(_ url: URL, frame: CGRect, origin: CGPoint) -> (@Sendable (CGPoint) -> PixelColor?)? {
        guard let small = Thumbnailer.cgImage(url: url, maxPixelSize: 1200), let image = redrawn(small) else { return nil }
        let pixels = PixelSampler(image), scale = CGFloat(image.width) / frame.width
        return { point in
            pixels.color(CGPoint(x: (point.x + origin.x - frame.minX) * scale, y: (point.y + origin.y - frame.minY) * scale))
                .map { PixelColor(red: Int($0[0]), green: Int($0[1]), blue: Int($0[2])) }
        }
    }

    /// The whole picture in screen points.
    static func imageFrame(area: CaptureArea, pixels: CGSize) -> CGRect {
        let ratio = max(1, (min(pixels.width / area.rect.width, pixels.height / area.rect.height)).rounded(.down))
        let size = CGSize(width: pixels.width / ratio, height: pixels.height / ratio)
        guard area.kind == .window, size.width > area.rect.width + 4 else { return area.rect }
        let side = (size.width - area.rect.width) / 2
        // The shadow is lower than the window: about 38 points above and 74 below.
        let above = (size.height - area.rect.height) * 0.34
        return CGRect(x: area.rect.minX - side, y: area.rect.minY - above, width: size.width, height: size.height)
    }

    private static func place(_ lines: [OCRLine], in frame: CGRect) -> [WindowText.Line] {
        lines.map { line in
            WindowText.Line(text: line.text, frame: CGRect(
                x: frame.minX + line.box.minX * frame.width, y: frame.minY + line.box.minY * frame.height,
                width: line.box.width * frame.width, height: line.box.height * frame.height
            ))
        }
    }

    private static func crop(_ source: CGImageSource, _ rect: CGRect, frame: CGRect, pixelWidth: Double) -> CGImage? {
        let scale = pixelWidth / frame.width
        let pixels = CGRect(x: (rect.minX - frame.minX) * scale, y: (rect.minY - frame.minY) * scale,
                            width: rect.width * scale, height: rect.height * scale).integral
        guard pixels.width > 20, pixels.height > 20,
              let image = CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCache: false] as CFDictionary),
              let part = image.cropping(to: pixels) else { return nil }
        // A cropped image keeps the whole original in memory, so draw a small copy.
        return redrawn(part)
    }

    private static func redrawn(_ part: CGImage) -> CGImage? {
        guard let context = CGContext(data: nil, width: part.width, height: part.height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(part, in: CGRect(x: 0, y: 0, width: part.width, height: part.height))
        return context.makeImage()
    }
}

/// Compares colors of two points.
private struct PixelSampler: Sendable {
    private let data: Data
    private let width: Int, height: Int, rowBytes: Int

    init(_ image: CGImage) {
        data = image.dataProvider?.data as Data? ?? Data()
        width = image.width
        height = image.height
        rowBytes = image.bytesPerRow
    }

    func same(_ a: CGPoint, _ b: CGPoint) -> Bool {
        guard let first = color(a), let second = color(b) else { return false }
        return zip(first, second).allSatisfy { abs(Int($0) - Int($1)) <= 5 }
    }

    func color(_ point: CGPoint) -> [UInt8]? {
        let x = Int(point.x), y = Int(point.y)
        guard x >= 0, y >= 0, x < width, y < height, data.count >= rowBytes * height else { return nil }
        let start = y * rowBytes + x * 4
        return Array(data[start..<start + 3])
    }
}
