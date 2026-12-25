import AppKit
import ImageIO

enum Thumbnailer {
    /// A downscaled copy without loading the full image into memory.
    static func cgImage(url: URL, maxPixelSize: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixelSize,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// Where a preview is shown, in pixels for Retina screens. History tiles stretch with the window.
    struct Box {
        var height: CGFloat
        var minWidth: CGFloat
        var maxWidth: CGFloat
    }

    static let shelfBox = Box(height: 100, minWidth: 152, maxWidth: 152)
    static let historyBox = Box(height: 272, minWidth: 360, maxWidth: 560)

    /// A preview that fills the box. It is cut from the top left corner, where headings are.
    static func thumbnail(for item: HistoryItem, box: Box = shelfBox) async -> NSImage? {
        let image: CGImage?
        if item.isVideo {
            image = await VideoInfo.frame(of: item.currentURL, maxPixelSize: max(box.maxWidth, box.height) * 1.4)
        } else {
            image = cover(url: item.currentURL, box: box)
        }
        guard let image else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }

    static func cover(url: URL, box: Box) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Double,
              let height = info[kCGImagePropertyPixelHeight] as? Double,
              width > 0, height > 0 else { return nil }
        // Small enough for memory, large enough to fill the box even for a very long screenshot.
        let scale = min(1, max(box.maxWidth / width, box.height / height))
        let longest = min(max(width, height) * scale, 4000)
        guard let image = cgImage(url: url, maxPixelSize: Int(longest.rounded(.up))) else { return nil }
        let part = coverRect(image: CGSize(width: image.width, height: image.height), box: box)
        guard part.width < CGFloat(image.width) || part.height < CGFloat(image.height),
              let cropped = image.cropping(to: part),
              let context = CGContext(
                data: nil, width: cropped.width, height: cropped.height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
              ) else { return image }
        // A cropped image keeps the whole original in memory, so draw a small copy.
        context.draw(cropped, in: CGRect(x: 0, y: 0, width: cropped.width, height: cropped.height))
        return context.makeImage() ?? cropped
    }

    /// The part of the image that can be visible in the box, starting from the top left corner.
    static func coverRect(image: CGSize, box: Box) -> CGRect {
        CGRect(x: 0, y: 0,
               width: min(image.width, (image.height * box.maxWidth / box.height).rounded()),
               height: min(image.height, (image.width * box.height / box.minWidth).rounded()))
    }
}
