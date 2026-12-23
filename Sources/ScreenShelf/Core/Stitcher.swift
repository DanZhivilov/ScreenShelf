import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Stitches several screenshots into one long image, top to bottom (chats, long pages).
/// Economical: reads only the sizes first, then decodes and draws images one at a time.
enum Stitcher {
    enum Failure: Error { case read, draw, write }

    /// Maximum result height in pixels; beyond it the image is scaled down.
    static let maxHeight = 16_000
    /// How many screenshots can be stitched at once.
    static let maxCount = 20

    /// Creates `<name>-stitched.png` (`-склейка.png` in Russian) next to the first screenshot and returns its URL.
    static func stitch(_ urls: [URL]) throws -> URL {
        let urls = Array(urls.prefix(maxCount))
        guard urls.count >= 2, let first = urls.first else { throw Failure.read }

        // 1. Sizes only, without decoding the images.
        var sizes: [(width: Int, height: Int)] = []
        var dpiProperties: [CFString: Any] = [:]
        for (index, url) in urls.enumerated() {
            guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
                  let width = props[kCGImagePropertyPixelWidth] as? Int,
                  let height = props[kCGImagePropertyPixelHeight] as? Int,
                  width > 0, height > 0
            else { throw Failure.read }
            sizes.append((width, height))
            if index == 0 {
                if let dpi = props[kCGImagePropertyDPIWidth] { dpiProperties[kCGImagePropertyDPIWidth] = dpi }
                if let dpi = props[kCGImagePropertyDPIHeight] { dpiProperties[kCGImagePropertyDPIHeight] = dpi }
            }
        }

        let maxWidth = sizes.map(\.width).max() ?? 1
        let totalHeight = sizes.reduce(0) { $0 + $1.height }
        let scale = min(1.0, Double(maxHeight) / Double(totalHeight))
        let canvasWidth = max(1, Int((Double(maxWidth) * scale).rounded()))
        let scaledHeights = sizes.map { max(1, Int((Double($0.height) * scale).rounded())) }
        let canvasHeight = scaledHeights.reduce(0, +)

        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(
                  data: nil, width: canvasWidth, height: canvasHeight, bitsPerComponent: 8,
                  bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              )
        else { throw Failure.draw }
        context.interpolationQuality = .high

        // 2. Draw one image at a time, narrow ones centered. In CG the Y axis points up, so start from the top.
        var top = canvasHeight
        for (index, url) in urls.enumerated() {
            let drawn: Bool = autoreleasepool {
                let width = max(1, Int((Double(sizes[index].width) * scale).rounded()))
                let height = scaledHeights[index]
                let image: CGImage?
                if scale < 1 {
                    image = Thumbnailer.cgImage(url: url, maxPixelSize: max(width, height))
                } else if let source = CGImageSourceCreateWithURL(url as CFURL, nil) {
                    image = CGImageSourceCreateImageAtIndex(source, 0, nil)
                } else {
                    image = nil
                }
                guard let image else { return false }
                top -= height
                let x = (canvasWidth - width) / 2
                context.draw(image, in: CGRect(x: x, y: top, width: width, height: height))
                return true
            }
            guard drawn else { throw Failure.read }
        }

        guard let output = context.makeImage() else { throw Failure.draw }

        let base = first.deletingPathExtension().lastPathComponent + tr("-склейка", "-stitched")
        let destinationURL = FileOrganizer.uniqueURL(
            in: first.deletingLastPathComponent(), base: base, ext: "png"
        )
        guard let destination = CGImageDestinationCreateWithURL(
            destinationURL as CFURL, UTType.png.identifier as CFString, 1, nil
        ) else { throw Failure.write }
        CGImageDestinationAddImage(destination, output, dpiProperties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw Failure.write }
        return destinationURL
    }
}
