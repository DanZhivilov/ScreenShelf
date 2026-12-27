import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Wrapper for passing immutable data (CGImage and similar) to a background task.
struct Unchecked<Value>: @unchecked Sendable {
    let value: Value
}

/// Everything done in the editor, so work can continue when it is reopened.
struct EditDocument: Codable, Equatable {
    var annotations: [Annotation] = []
    var background: BeautyStyle?
    /// Crop (source pixels, Y axis down). nil means no crop.
    var crop: CGRect?
    /// Coordinates are on the picture as it is shown. nil: from 2.14.2 and earlier, on the pixels as they lie in the file.
    var upright: Bool?
}

/// Renders the final image and writes it over the source file.
enum EditorRenderer {
    // The Core Image engine lives only while an editor is open.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var sharedContext: CIContext?
    nonisolated(unsafe) private static var sessions = 0

    /// An editor was opened.
    static func beginSession() {
        lock.lock()
        sessions += 1
        lock.unlock()
    }

    /// An editor was closed. After the last one, the engine's memory goes back to the system.
    static func endSession() {
        lock.lock()
        sessions = max(0, sessions - 1)
        if sessions == 0 { sharedContext = nil }
        lock.unlock()
    }

    private static var ciContext: CIContext {
        lock.lock()
        defer { lock.unlock() }
        if let context = sharedContext { return context }
        let context = CIContext(options: [.cacheIntermediates: false])
        if sessions > 0 { sharedContext = context }
        return context
    }

    static func rgbSpace(of image: CGImage) -> CGColorSpace {
        if let space = image.colorSpace, space.model == .rgb { return space }
        return CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
    }

    /// Full image, upright as every app shows it, and its properties (DPI and so on).
    /// Saved files get no EXIF orientation, so nothing turns them a second time.
    static func load(_ url: URL) -> (image: CGImage, properties: [CFString: Any])? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        var properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        guard let orientation = ImageOrientation(properties) else {
            return CGImageSourceCreateImageAtIndex(source, 0, nil).map { ($0, properties) }
        }
        let size = orientation.upright(orientation.stored)
        guard let image = Thumbnailer.cgImage(url: url, maxPixelSize: Int(max(size.width, size.height))),
              image.width == Int(size.width), image.height == Int(size.height) else { return nil }
        if orientation.isTurned {
            let dpi = properties[kCGImagePropertyDPIWidth]
            properties[kCGImagePropertyDPIWidth] = properties[kCGImagePropertyDPIHeight]
            properties[kCGImagePropertyDPIHeight] = dpi
        }
        return (image, properties)
    }

    /// Area in pixels (Y axis down), clipped to the image bounds.
    static func clampedRect(_ raw: CGRect, in image: CGImage) -> CGRect? {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let rect = raw.standardized.intersection(bounds).integral
        guard !rect.isNull, rect.width >= 1, rect.height >= 1 else { return nil }
        return rect
    }

    /// Radius of a blur or size of a mosaic cell, in pixels.
    private static func grain(of size: CGSize, kind: BlurKind, strength: Double, unit: CGFloat) -> CGFloat {
        let amount = CGFloat(min(max(strength, 0), 1))
        // At maximum strength a blur is a smooth color patch, the text can't be guessed.
        let minimum = unit * (kind == .blur ? 4 : 6)
        let maximum = max(minimum, kind == .blur ? max(size.width, size.height) * 0.3 : min(size.width, size.height) * 0.5)
        return minimum + (maximum - minimum) * amount
    }

    /// Nothing in the place can be read: it is covered completely, and the blur is larger than its letters.
    /// If in doubt, the answer is no.
    static func hides(_ place: CGRect, under annotation: Annotation, unit: CGFloat) -> Bool {
        guard case let .blur(raw, kind, strength) = annotation.shape else { return false }
        let area = raw.standardized
        // Areas are drawn on whole pixels.
        guard area.insetBy(dx: -1, dy: -1).contains(place) else { return false }
        let grain = grain(of: area.size, kind: kind, strength: strength, unit: unit)
        switch kind {
        case .blur: return grain >= place.height / 2
        case .pixelate: return grain >= place.height
        case .cover: return true
        }
    }

    /// Effect inside the area only: nearby text doesn't bleed in and edges stay sharp.
    /// region uses Core Image coordinates (Y axis up).
    private static func hidden(_ input: CIImage, region: CGRect, kind: BlurKind,
                               strength: Double, unit: CGFloat) -> CIImage {
        let source = input.cropped(to: region).clampedToExtent()
        let grain = grain(of: region.size, kind: kind, strength: strength, unit: unit)
        switch kind {
        case .blur:
            return source.applyingGaussianBlur(sigma: Double(grain)).cropped(to: region)
        case .pixelate:
            let filter = CIFilter.pixellate()
            filter.inputImage = source
            filter.scale = Float(grain)
            filter.center = CGPoint(x: region.minX, y: region.minY)
            return (filter.outputImage ?? source).cropped(to: region)
        case .cover:
            return cover(input, region: region, unit: unit)
        }
    }

    /// An opaque mosaic for private data. Its color comes from the edge of the area, where there is no text,
    /// and its pattern is always the same, so there is nothing to recover the text from.
    /// It is darker than a light background and lighter than a dark one, so the hidden place is easy to see.
    private static func cover(_ input: CIImage, region: CGRect, unit: CGFloat) -> CIImage {
        let tone = coverTone(on: edgeColor(input, region: region))
        let cell = max(unit * 4, (min(region.width, region.height) / 3).rounded(.up))
        let columns = Int((region.width / cell).rounded(.up)), rows = Int((region.height / cell).rounded(.up))
        var pixels = [UInt8](repeating: 255, count: columns * rows * 4)
        for row in 0..<rows {
            for column in 0..<columns {
                let shade = Double((column * 7 + row * 5 + column * row * 3) % 8) / 7 - 0.5
                for channel in 0..<3 {
                    pixels[(row * columns + column) * 4 + channel] = UInt8(min(max(tone[channel] + shade * 30, 0), 255))
                }
            }
        }
        let mosaic = CIImage(bitmapData: Data(pixels), bytesPerRow: columns * 4, size: CGSize(width: columns, height: rows),
                             format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
        return mosaic.samplingNearest()
            .transformed(by: CGAffineTransform(scaleX: cell, y: cell))
            .transformed(by: CGAffineTransform(translationX: region.minX, y: region.minY))
            .cropped(to: region)
    }

    /// sRGB, 0...255.
    static func coverTone(on background: [Double]) -> [Double] {
        let light = 0.299 * background[0] + 0.587 * background[1] + 0.114 * background[2]
        return background.map { light > 110 ? $0 * 0.6 : $0 + (255 - $0) * 0.42 }
    }

    /// The most common color along the top and bottom edges of the area.
    private static func edgeColor(_ input: CIImage, region: CGRect) -> [Double] {
        let width = Int(region.width)
        var samples: [[UInt8]] = [[], [], []]
        for y in [region.minY, region.maxY - 1] {
            var row = [UInt8](repeating: 0, count: width * 4)
            ciContext.render(input, toBitmap: &row, rowBytes: width * 4, bounds: CGRect(x: region.minX, y: y, width: CGFloat(width), height: 1),
                             format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB))
            for channel in 0..<3 { samples[channel] += stride(from: channel, to: row.count, by: 4).map { row[$0] } }
        }
        return samples.map { Double($0.sorted()[$0.count / 2]) }
    }

    /// Preview patch: only the selected area is computed, not the whole image.
    static func blurPatch(of image: CGImage, rect raw: CGRect, kind: BlurKind,
                          strength: Double, unit: CGFloat) -> (image: CGImage, rect: CGRect)? {
        guard let rect = clampedRect(raw, in: image) else { return nil }
        let height = CGFloat(image.height)
        let region = CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
        let effect = hidden(CIImage(cgImage: image), region: region, kind: kind, strength: strength, unit: unit)
        guard let patch = ciContext.createCGImage(
            effect, from: region, format: .RGBA8, colorSpace: rgbSpace(of: image)
        ) else { return nil }
        return (patch, rect)
    }

    /// All blurs in order, at full resolution (for saving).
    /// nil: they could not be drawn. The picture without them must never be saved instead.
    static func applyBlurs(to image: CGImage, _ annotations: [Annotation], unit: CGFloat) -> CGImage? {
        let blurs = annotations.filter(\.isBlur)
        guard !blurs.isEmpty else { return image }

        let height = CGFloat(image.height)
        var output = CIImage(cgImage: image)
        let extent = output.extent

        for annotation in blurs {
            guard case let .blur(raw, kind, strength) = annotation.shape,
                  let rect = clampedRect(raw, in: image) else { continue }
            let region = CGRect(x: rect.minX, y: height - rect.maxY, width: rect.width, height: rect.height)
            output = hidden(output, region: region, kind: kind, strength: strength, unit: unit)
                .composited(over: output)
        }

        return ciContext.createCGImage(output, from: extent, format: .RGBA8, colorSpace: rgbSpace(of: image))
    }

    /// Full-resolution result: blurs, arrows, frames, lines, text, crop and background.
    static func render(base: CGImage, document: EditDocument, unit: CGFloat) -> CGImage? {
        guard let blurred = applyBlurs(to: base, document.annotations, unit: unit) else { return nil }
        let width = blurred.width
        let height = blurred.height
        guard let context = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: rgbSpace(of: base), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }

        context.draw(blurred, in: CGRect(x: 0, y: 0, width: width, height: height))
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        for annotation in document.annotations where !annotation.isBlur {
            AnnotationPainter.draw(annotation, in: context, shadowScale: 1)
        }
        guard var edited = context.makeImage() else { return nil }

        if let crop = document.crop, let rect = clampedRect(crop, in: edited),
           let cropped = edited.cropping(to: rect) {
            edited = cropped
        }

        if let style = document.background {
            return Beautifier.compose(edited, style: style)
        }
        return edited
    }

    enum Failure: Error { case write }

    /// Writes the image over the file: a temporary file first, then an atomic replace.
    /// beforeReplace gets the finished temporary file and can still stop everything.
    static func write(_ image: CGImage, over url: URL, sourceProperties: [CFString: Any],
                      beforeReplace: (URL) throws -> Void = { _ in }) throws {
        let temp = try encode(image, nextTo: url, sourceProperties: sourceProperties)
        do {
            try beforeReplace(temp)
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
        // The new file has no EXIF, place or thumbnail, but macOS moves the attributes of the old one to it.
        // This one is the address the picture was downloaded from, and the original is still there.
        if removexattr(url.path, "com.apple.metadata:kMDItemWhereFroms", 0) != 0, errno != ENOATTR {
            Log.files.error("Couldn't remove the source address: \(errno)")
        }
    }

    private static let writable = Set(CGImageDestinationCopyTypeIdentifiers() as? [String] ?? [])

    /// A hidden temporary file in the same folder and format. PNG if macOS can't write the format (WebP).
    static func encode(_ image: CGImage, nextTo url: URL, sourceProperties: [CFString: Any]) throws -> URL {
        var ext = url.pathExtension
        var type = UTType(filenameExtension: ext) ?? .png
        if !writable.contains(type.identifier) { (ext, type) = ("png", .png) }
        let temp = url.deletingLastPathComponent()
            .appendingPathComponent(".screenshelf-edit-\(UUID().uuidString)")
            .appendingPathExtension(ext)

        guard let destination = CGImageDestinationCreateWithURL(
            temp as CFURL, type.identifier as CFString, 1, nil
        ) else { throw Failure.write }

        var properties: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: 0.95]
        if let dpi = sourceProperties[kCGImagePropertyDPIWidth] { properties[kCGImagePropertyDPIWidth] = dpi }
        if let dpi = sourceProperties[kCGImagePropertyDPIHeight] { properties[kCGImagePropertyDPIHeight] = dpi }
        CGImageDestinationAddImage(destination, image, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else {
            try? FileManager.default.removeItem(at: temp)
            throw Failure.write
        }
        return temp
    }
}
