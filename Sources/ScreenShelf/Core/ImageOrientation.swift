import CoreGraphics
import Foundation
import ImageIO

/// How a photo lies in its file. Phones save the pixels on their side and tell viewers how to turn them.
struct ImageOrientation {
    /// 2...8, as in EXIF.
    private let value: Int
    /// Size of the pixels in the file.
    let stored: CGSize

    /// nil: the picture is upright already, as all screenshots are.
    init?(_ properties: [CFString: Any]) {
        guard let value = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue, (2...8).contains(value),
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue else { return nil }
        self.value = value
        stored = CGSize(width: width, height: height)
    }

    init?(of url: URL) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        self.init(properties)
    }

    /// Width and height change places.
    var isTurned: Bool { value > 4 }

    func upright(_ size: CGSize) -> CGSize {
        isTurned ? CGSize(width: size.height, height: size.width) : size
    }

    /// From a place in the file to the same place on the upright picture.
    func upright(_ point: CGPoint) -> CGPoint {
        let x = point.x, y = point.y
        let right = stored.width - x, bottom = stored.height - y
        switch value {
        case 2: return CGPoint(x: right, y: y)
        case 3: return CGPoint(x: right, y: bottom)
        case 4: return CGPoint(x: x, y: bottom)
        case 5: return CGPoint(x: y, y: x)
        case 6: return CGPoint(x: bottom, y: x)
        case 7: return CGPoint(x: bottom, y: right)
        default: return CGPoint(x: y, y: right)
        }
    }

    func upright(_ raw: CGRect) -> CGRect {
        let rect = raw.standardized
        let from = upright(CGPoint(x: rect.minX, y: rect.minY)), to = upright(CGPoint(x: rect.maxX, y: rect.maxY))
        return CGRect(x: from.x, y: from.y, width: to.x - from.x, height: to.y - from.y).standardized
    }

    /// Edits made by 2.14.2 and earlier, moved to the upright picture. Text keeps its center.
    func upright(_ document: EditDocument) -> EditDocument {
        var result = document
        result.crop = document.crop.map(upright)
        result.annotations = document.annotations.map { annotation in
            var annotation = annotation
            switch annotation.shape {
            case let .blur(rect, kind, strength): annotation.shape = .blur(upright(rect), kind, strength)
            case let .rect(rect): annotation.shape = .rect(upright(rect))
            case let .arrow(from, to): annotation.shape = .arrow(upright(from), upright(to))
            case let .pen(points): annotation.shape = .pen(points.map(upright))
            case let .text(_, string):
                let bounds = annotation.bounds, center = upright(CGPoint(x: bounds.midX, y: bounds.midY))
                annotation.shape = .text(CGPoint(x: center.x - bounds.width / 2, y: center.y - bounds.height / 2), string)
            }
            return annotation
        }
        return result
    }
}
