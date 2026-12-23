import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Стиль фона для «красивого скрина».
enum BeautyStyle: String, CaseIterable, Identifiable, Sendable, Codable {
    case sunset = "Закат"
    case ocean = "Океан"
    case mint = "Мята"
    case graphite = "Графит"

    var id: String { rawValue }

    /// Для показа. rawValue сохраняется в файлы — его не меняем.
    var title: String {
        switch self {
        case .sunset: tr("Закат", "Sunset")
        case .ocean: tr("Океан", "Ocean")
        case .mint: tr("Мята", "Mint")
        case .graphite: tr("Графит", "Graphite")
        }
    }

    /// Цвета градиента (sRGB 0…1): от левого верхнего угла к правому нижнему.
    var colors: [(Double, Double, Double)] {
        switch self {
        case .sunset: [(1.00, 0.55, 0.40), (0.93, 0.30, 0.62), (0.55, 0.32, 0.90)]
        case .ocean: [(0.22, 0.78, 0.98), (0.25, 0.40, 0.95)]
        case .mint: [(0.58, 0.95, 0.76), (0.13, 0.68, 0.64)]
        case .graphite: [(0.32, 0.33, 0.38), (0.10, 0.10, 0.12)]
        }
    }
}

/// Кладёт скрин на градиентный фон со скруглением и тенью — готово для соцсетей.
/// Работает целиком на Маке через CoreGraphics, без сети.
enum Beautifier {
    enum Failure: Error { case read, draw, write }

    /// Отступ вокруг скрина (в пикселях).
    static func padding(for size: CGSize) -> CGFloat {
        (max(size.width, size.height) * 0.08).rounded()
    }

    /// Радиус скругления скрина (в пикселях).
    static func radius(for size: CGSize) -> CGFloat {
        max(10, min(size.width, size.height) * 0.025)
    }

    /// Картинка на фоне: тот же размер скрина + отступы со всех сторон.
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

        // Фон: от левого верхнего угла к правому нижнему (в CG ось Y вверх).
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

        // Тень под скрином.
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

        // Сам скрин со скруглёнными углами.
        context.saveGState()
        context.addPath(shape)
        context.clip()
        context.draw(image, in: rect)
        context.restoreGState()

        return context.makeImage()
    }

    /// Создаёт рядом с исходником файл `<имя>-красиво.png` (`-styled.png`) и возвращает его адрес.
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

        // Сохраняем плотность пикселей (Retina 144 dpi), чтобы картинка открывалась в своём размере.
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
