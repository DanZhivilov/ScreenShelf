import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Background style for a styled screenshot.
enum BeautyStyle: String, CaseIterable, Identifiable, Sendable, Codable {
    case sunset = "Закат"
    case ocean = "Океан"
    case mint = "Мята"
    case graphite = "Графит"

    var id: String { rawValue }

    /// For display. rawValue is saved to files and must not change.
    var title: String {
        switch self {
        case .sunset: tr("Закат", "Sunset")
        case .ocean: tr("Океан", "Ocean")
        case .mint: tr("Мята", "Mint")
        case .graphite: tr("Графит", "Graphite")
        }
    }

    /// Gradient colors (sRGB 0…1), from the top left to the bottom right.
    var colors: [(Double, Double, Double)] {
        switch self {
        case .sunset: [(1.00, 0.55, 0.40), (0.93, 0.30, 0.62), (0.55, 0.32, 0.90)]
        case .ocean: [(0.22, 0.78, 0.98), (0.25, 0.40, 0.95)]
        case .mint: [(0.58, 0.95, 0.76), (0.13, 0.68, 0.64)]
        case .graphite: [(0.32, 0.33, 0.38), (0.10, 0.10, 0.12)]
        }
    }
}

/// Places a screenshot on a gradient background with rounded corners and a shadow, ready for social media.
/// Runs entirely on the Mac with CoreGraphics, no network.
enum Beautifier {
    enum Failure: Error { case read, draw, write }

    /// Padding around the screenshot (in pixels).
    static func padding(for size: CGSize) -> CGFloat {
        (max(size.width, size.height) * 0.08).rounded()
    }

    /// Corner radius of the screenshot (in pixels).
    static func radius(for size: CGSize) -> CGFloat {
        max(10, min(size.width, size.height) * 0.025)
    }

    /// Image on a background: the original size plus padding on every side.
    static func compose(_ image: CGImage, style: BeautyStyle) -> CGImage? {
        let size = CGSize(width: image.width, height: image.height)
        let padding = padding(for: size)
        let radius = radius(for: size)
        let canvasWidth = Int(size.width + padding * 2)
        let canvasHeight = Int(size.height + padding * 2)

        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: canvasWidth, height: canvasHeight, bitsPerComponent: 8,
                  bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { return nil }

        // Background: top left to bottom right (in CG the Y axis points up).
        let colors = style.colors.map { CGColor(srgbRed: $0.0, green: $0.1, blue: $0.2, alpha: 1) }
        guard let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: nil)
        else { return nil }
        context.drawLinearGradient(
            gradient,
            start: CGPoint(x: 0, y: CGFloat(canvasHeight)),
            end: CGPoint(x: CGFloat(canvasWidth), y: 0),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
        )

        let rect = CGRect(x: padding, y: padding, width: size.width, height: size.height)
        let shape = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)

        // Shadow under the screenshot.
        context.saveGState()
        context.setShadow(
            offset: CGSize(width: 0, height: -padding * 0.12),
            blur: padding * 0.45,
            color: CGColor(gray: 0, alpha: 0.4)
        )
        context.addPath(shape)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fillPath()
        context.restoreGState()

        // The screenshot itself with rounded corners.
        context.saveGState()
        context.addPath(shape)
        context.clip()
        context.draw(image, in: rect)
        context.restoreGState()

        return context.makeImage()
    }

    /// Creates `<name>-styled.png` (`-красиво.png` in Russian) next to the source and returns its URL.
    static func render(_ source: URL, style: BeautyStyle) throws -> URL {
        guard let imageSource = CGImageSourceCreateWithURL(source as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(imageSource, 0, nil)
        else { throw Failure.read }
        guard let output = compose(image, style: style) else { throw Failure.draw }

        let base = source.deletingPathExtension().lastPathComponent + tr("-красиво", "-styled")
        let destinationURL = FileOrganizer.uniqueURL(
            in: source.deletingLastPathComponent(), base: base, ext: "png"
        )
        guard let destination = CGImageDestinationCreateWithURL(
            destinationURL as CFURL, UTType.png.identifier as CFString, 1, nil
        ) else { throw Failure.write }

        // Keep the pixel density (Retina 144 dpi) so the image opens at its real size.
        var properties: [CFString: Any] = [:]
        if let sourceProps = CGImageSourceCopyPropertiesAtIndex(imageSource, 0, nil) as? [CFString: Any] {
            if let dpi = sourceProps[kCGImagePropertyDPIWidth] { properties[kCGImagePropertyDPIWidth] = dpi }
            if let dpi = sourceProps[kCGImagePropertyDPIHeight] { properties[kCGImagePropertyDPIHeight] = dpi }
        }
        CGImageDestinationAddImage(destination, output, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.write }
        return destinationURL
    }
}
