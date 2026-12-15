import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Обёртка, чтобы передать неизменяемые данные (CGImage и т.п.) в фоновую задачу.
struct Unchecked<Value>: @unchecked Sendable {
    let value: Value
}

/// Всё, что сделано в редакторе, — чтобы при повторном открытии можно было продолжить.
struct EditDocument: Codable {
    var annotations: [Annotation] = []
    var background: BeautyStyle?
    /// Обрезка (пиксели исходника, ось Y вниз). nil — без обрезки.
    var crop: CGRect?
}

/// Сборка итоговой картинки и запись поверх исходного файла.
enum EditorRenderer {
    // Движок Core Image живёт только пока открыт редактор, потом освобождается.
    private static let lock = NSLock()
    nonisolated(unsafe) private static var sharedContext: CIContext?
    nonisolated(unsafe) private static var sessions = 0

    /// Редактор открылся.
    static func beginSession() {
        lock.lock()
        sessions += 1
        lock.unlock()
    }

    /// Редактор закрылся — когда закрыт последний, память движка возвращается системе.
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

    /// Полное изображение и его свойства (DPI и т.п.).
    static func load(_ url: URL) -> (image: CGImage, properties: [CFString: Any])? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return nil }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] ?? [:]
        return (image, properties)
    }

    /// Область в пикселях (ось Y вниз), обрезанная по краям картинки.
    static func clampedRect(_ raw: CGRect, in image: CGImage) -> CGRect? {
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let rect = raw.standardized.intersection(bounds).integral
        guard !rect.isNull, rect.width >= 1, rect.height >= 1 else { return nil }
        return rect
    }

    /// Эффект только внутри области: соседний текст не «протекает», края чёткие.
    /// region — в координатах Core Image (ось Y вверх).
    private static func hidden(_ input: CIImage, region: CGRect, kind: BlurKind,
                               strength: Double, unit: CGFloat) -> CIImage {
        let source = input.cropped(to: region).clampedToExtent()
        let longSide = max(region.width, region.height)
        let shortSide = min(region.width, region.height)
        let amount = CGFloat(min(max(strength, 0), 1))
        switch kind {
        case .blur:
            // На максимуме — гладкое пятно цвета, текст не угадать.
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
        }
    }

    /// Кусочек для превью: считается только выделенная область, а не вся картинка.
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

    /// Все размытия по очереди, в полном разрешении (для сохранения).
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

    /// Итог в полном разрешении: размытия, стрелки, рамки, линии, текст, обрезка и фон.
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

    /// Записывает картинку поверх файла: сначала во временный файл, потом атомарная замена.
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

/// Оригиналы до первой правки и «проект» правок — чтобы вернуть «как было» или продолжить.
enum EditBackup {
    private static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("ScreenShelf/Originals", isDirectory: true)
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

    /// Оригинал, если скрин уже правили.
    static func originalURL(_ id: UUID) -> URL? {
        exists(id) ? url(for: id) : nil
    }

    /// Сохраняет копию только перед первой правкой — дальше оригинал не перезаписывается.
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

    /// Возвращает оригинал на место текущего файла и удаляет копию.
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
