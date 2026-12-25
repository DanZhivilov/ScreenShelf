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
struct EditDocument: Codable {
    var annotations: [Annotation] = []
    var background: BeautyStyle?
    /// Crop (source pixels, Y axis down). nil means no crop.
    var crop: CGRect?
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

    /// Full image and its properties (DPI and so on).
    static func load(_ url: URL) -> (image: CGImage, properties: [CFString: Any])? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        return (image, properties)
    }

    /// Area in pixels (Y axis down), clipped to the image bounds.
    static func clampedRect(_ raw: CGRect, in image: CGImage) -> CGRect? {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let rect = raw.standardized.intersection(bounds).integral
        guard !rect.isNull, rect.width >= 1, rect.height >= 1 else { return nil }
        return rect
    }

    /// Effect inside the area only: nearby text doesn't bleed in and edges stay sharp.
    /// region uses Core Image coordinates (Y axis up).
    private static func hidden(_ input: CIImage, region: CGRect, kind: BlurKind,
                               strength: Double, unit: CGFloat) -> CIImage {
        let source = input.cropped(to: region).clampedToExtent()
        let longSide = max(region.width, region.height)
        let shortSide = min(region.width, region.height)
        let amount = CGFloat(min(max(strength, 0), 1))
        switch kind {
        case .blur:
            // At maximum strength: a smooth color patch, the text can't be guessed.
            let minimum = unit * 4
            let maximum = max(minimum, longSide * 0.3)
            let sigma = minimum + (maximum - minimum) * amount
            return source.applyingGaussianBlur(sigma: Double(sigma)).cropped(to: region)
        case .pixelate:
            let minimum = unit * 6
            let maximum = max(minimum, shortSide * 0.5)
            let filter = CIFilter.pixellate()
            filter.inputImage = source
            filter.scale = Float(minimum + (maximum - minimum) * amount)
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
    static func applyBlurs(to image: CGImage, _ annotations: [Annotation], unit: CGFloat) -> CGImage {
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

        return ciContext.createCGImage(output, from: extent, format: .RGBA8, colorSpace: rgbSpace(of: image)) ?? image
    }

    /// Full-resolution result: blurs, arrows, frames, lines, text, crop and background.
    static func render(base: CGImage, document: EditDocument, unit: CGFloat) -> CGImage? {
        let blurred = applyBlurs(to: base, document.annotations, unit: unit)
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
    static func write(_ image: CGImage, over url: URL, sourceProperties: [CFString: Any]) throws {
        let ext = url.pathExtension
        let type = UTType(filenameExtension: ext) ?? .png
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
        do {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: temp)
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
    }
}

/// Originals from before the first edit plus the edit "project", to restore or continue later.
enum EditBackup {
    private static var directory: URL {
        AppFolder.url.appendingPathComponent("Originals", isDirectory: true)
    }

    private static func url(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString)
    }

    private static func documentURL(for id: UUID) -> URL {
        directory.appendingPathComponent(id.uuidString + ".json")
    }

    static func exists(_ id: UUID) -> Bool {
        FileManager.default.fileExists(atPath: url(for: id).path)
    }

    /// The original, if the screenshot has been edited.
    static func originalURL(_ id: UUID) -> URL? {
        exists(id) ? url(for: id) : nil
    }

    /// Makes a copy only before the first edit, so the original is never overwritten.
    static func saveIfNeeded(_ id: UUID, from source: URL) throws {
        guard !exists(id) else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: source, to: url(for: id))
    }

    static func loadDocument(_ id: UUID) -> EditDocument? {
        guard let data = try? Data(contentsOf: documentURL(for: id)) else { return nil }
        return try? JSONDecoder().decode(EditDocument.self, from: data)
    }

    static func saveDocument(_ document: EditDocument, for id: UUID) {
        guard let data = try? JSONEncoder().encode(document) else { return }
        try? data.write(to: documentURL(for: id), options: .atomic)
    }

    /// Puts the original back in place of the current file and deletes the copy.
    static func restore(_ id: UUID, to destination: URL) throws {
        let temp = destination.deletingLastPathComponent()
            .appendingPathComponent(".screenshelf-restore-\(UUID().uuidString)")
            .appendingPathExtension(destination.pathExtension)
        try FileManager.default.copyItem(at: url(for: id), to: temp)
        do {
            _ = try FileManager.default.replaceItemAt(destination, withItemAt: temp)
        } catch {
            try? FileManager.default.removeItem(at: temp)
            throw error
        }
        remove(id)
    }

    static func remove(_ id: UUID) {
        try? FileManager.default.removeItem(at: url(for: id))
        try? FileManager.default.removeItem(at: documentURL(for: id))
    }
}
