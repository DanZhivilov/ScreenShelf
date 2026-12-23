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

    static func thumbnail(for item: HistoryItem) async -> NSImage? {
        let image: CGImage?
        if item.isVideo {
            image = await VideoInfo.frame(of: item.currentURL, maxPixelSize: 200)
        } else {
            image = cgImage(url: item.currentURL, maxPixelSize: 200)
        }
        guard let image else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}
