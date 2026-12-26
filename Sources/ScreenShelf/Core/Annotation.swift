import AppKit
import CoreGraphics

/// Editor tools.
enum EditorTool: String, CaseIterable, Identifiable {
    case select, blur, arrow, rect, pen, text, crop

    var id: String { rawValue }

    var title: String {
        switch self {
        case .select: return tr("Выделить и двигать", "Select and move")
        case .blur: return tr("Размытие", "Blur")
        case .arrow: return tr("Стрелка", "Arrow")
        case .rect: return tr("Рамка", "Rectangle")
        case .pen: return tr("Карандаш", "Pencil")
        case .text: return tr("Текст", "Text")
        case .crop: return tr("Обрезка", "Crop")
        }
    }

    /// One word under the icon.
    var caption: String {
        self == .select ? tr("Выбор", "Select") : title
    }

    var symbol: String {
        switch self {
        case .select: return "cursorarrow"
        case .blur: return "drop"
        case .arrow: return "arrow.up.right"
        case .rect: return "rectangle"
        case .pen: return "pencil.tip"
        case .text: return "textformat"
        case .crop: return "crop"
        }
    }

    /// Key without modifiers.
    var key: Character {
        switch self {
        case .select: return "v"
        case .blur: return "b"
        case .arrow: return "a"
        case .rect: return "r"
        case .pen: return "p"
        case .text: return "t"
        case .crop: return "c"
        }
    }

    /// Physical position of the same key, for Russian and other non-Latin layouts.
    var keyCode: UInt16 {
        switch self {
        case .select: return 9
        case .blur: return 11
        case .arrow: return 0
        case .rect: return 15
        case .pen: return 35
        case .text: return 17
        case .crop: return 8
        }
    }
}

/// How to hide an area.
enum BlurKind: String, CaseIterable, Identifiable, Codable {
    case blur, pixelate
    /// An opaque mosaic. Nothing of the hidden text gets into it, see EditorRenderer.cover.
    case cover

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blur: return tr("Размытие", "Blur")
        case .pixelate: return tr("Пиксели", "Pixels")
        case .cover: return tr("Плашка", "Cover")
        }
    }
}

/// Colors for arrows, frames, pencil and text.
enum InkColor: String, CaseIterable, Identifiable, Codable {
    case red, orange, yellow, green, blue, white, black

    var id: String { rawValue }

    var rgb: (Double, Double, Double) {
        switch self {
        case .red: return (1.00, 0.23, 0.19)
        case .orange: return (1.00, 0.58, 0.00)
        case .yellow: return (1.00, 0.84, 0.04)
        case .green: return (0.20, 0.78, 0.35)
        case .blue: return (0.04, 0.52, 1.00)
        case .white: return (1.00, 1.00, 1.00)
        case .black: return (0.08, 0.08, 0.09)
        }
    }

    var cgColor: CGColor {
        CGColor(srgbRed: rgb.0, green: rgb.1, blue: rgb.2, alpha: 1)
    }

    var title: String {
        switch self {
        case .red: return tr("Красный", "Red")
        case .orange: return tr("Оранжевый", "Orange")
        case .yellow: return tr("Жёлтый", "Yellow")
        case .green: return tr("Зелёный", "Green")
        case .blue: return tr("Синий", "Blue")
        case .white: return tr("Белый", "White")
        case .black: return tr("Чёрный", "Black")
        }
    }
}

/// Line width (and text size).
enum InkWidth: Int, CaseIterable, Identifiable {
    case thin = 1, medium, thick

    var id: Int { rawValue }

    /// Line width in image "units" (see EditorModel.unit).
    var factor: CGFloat {
        switch self {
        case .thin: return 2.5
        case .medium: return 4
        case .thick: return 7
        }
    }

    /// Text size in image "units".
    var textFactor: CGFloat {
        switch self {
        case .thin: return 18
        case .medium: return 28
        case .thick: return 44
        }
    }

    /// Size of the sample dot in the toolbar.
    var dot: CGFloat {
        switch self {
        case .thin: return 5
        case .medium: return 8
        case .thick: return 12
        }
    }

    var title: String {
        switch self {
        case .thin: return tr("Тонкая", "Thin")
        case .medium: return tr("Средняя", "Medium")
        case .thick: return tr("Толстая", "Thick")
        }
    }
}

/// A single edit. Coordinates are image pixels with the origin at the top left.
struct Annotation: Identifiable, Codable, Equatable {
    enum Shape: Codable, Equatable {
        /// Area and strength 0…1.
        case blur(CGRect, BlurKind, Double)
        case arrow(CGPoint, CGPoint)
        case pen([CGPoint])
        case rect(CGRect)
        /// Top-left corner of the text and the text itself.
        case text(CGPoint, String)
    }

    var id = UUID()
    var shape: Shape
    var ink: InkColor
    /// Line width, or font size for text (in image pixels).
    var width: CGFloat

    var color: CGColor { ink.cgColor }

    var isBlur: Bool {
        if case .blur = shape { return true }
        return false
    }

    var isText: Bool {
        if case .text = shape { return true }
        return false
    }

    /// Occupied area (for the selection frame).
    var bounds: CGRect {
        switch shape {
        case let .blur(rect, _, _):
            return rect.standardized
        case let .rect(rect):
            return rect.standardized.insetBy(dx: -width / 2, dy: -width / 2)
        case let .arrow(from, to):
            return CGRect(
                x: min(from.x, to.x), y: min(from.y, to.y),
                width: abs(to.x - from.x), height: abs(to.y - from.y)
            ).insetBy(dx: -width * 2.5, dy: -width * 2.5)
        case let .pen(points):
            guard let first = points.first else { return .zero }
            var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
            for point in points {
                minX = min(minX, point.x)
                maxX = max(maxX, point.x)
                minY = min(minY, point.y)
                maxY = max(maxY, point.y)
            }
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
                .insetBy(dx: -width / 2, dy: -width / 2)
        case let .text(origin, string):
            return CGRect(origin: origin, size: AnnotationPainter.textSize(string, fontSize: width))
        }
    }

    /// Whether a click hits the edit. tolerance is the margin in image pixels.
    func hitTest(_ point: CGPoint, tolerance: CGFloat) -> Bool {
        let reach = tolerance + width / 2
        switch shape {
        case let .blur(rect, _, _):
            return rect.standardized.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        case let .rect(raw):
            // Frames are grabbed by the edge, whatever is inside stays clickable.
            let rect = raw.standardized
            let outer = rect.insetBy(dx: -reach, dy: -reach)
            let inner = rect.insetBy(dx: reach, dy: reach)
            return outer.contains(point) && !inner.contains(point)
        case let .arrow(from, to):
            return Self.distance(from: point, to: from, to) <= reach * 1.5
        case let .pen(points):
            guard let first = points.first else { return false }
            if points.count == 1 { return hypot(point.x - first.x, point.y - first.y) <= reach }
            for index in 1..<points.count where Self.distance(from: point, to: points[index - 1], points[index]) <= reach {
                return true
            }
            return false
        case .text:
            return bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        }
    }

    /// Distance from a point to a segment.
    static func distance(from point: CGPoint, to start: CGPoint, _ end: CGPoint) -> CGFloat {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return hypot(point.x - start.x, point.y - start.y) }
        let t = max(0, min(1, ((point.x - start.x) * dx + (point.y - start.y) * dy) / lengthSquared))
        return hypot(point.x - (start.x + t * dx), point.y - (start.y + t * dy))
    }
}

extension Annotation.Shape {
    /// The same edit moved by delta.
    func offset(by delta: CGVector) -> Annotation.Shape {
        func move(_ point: CGPoint) -> CGPoint {
            CGPoint(x: point.x + delta.dx, y: point.y + delta.dy)
        }
        switch self {
        case let .blur(rect, kind, strength):
            return .blur(rect.offsetBy(dx: delta.dx, dy: delta.dy), kind, strength)
        case let .arrow(from, to):
            return .arrow(move(from), move(to))
        case let .pen(points):
            return .pen(points.map(move))
        case let .rect(rect):
            return .rect(rect.offsetBy(dx: delta.dx, dy: delta.dy))
        case let .text(origin, string):
            return .text(move(origin), string)
        }
    }
}

/// Draws edits. The context uses image pixels with the Y axis pointing down.
enum AnnotationPainter {
    /// Label font: SF Rounded, bold.
    static func font(size: CGFloat) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: .bold)
        if let rounded = base.fontDescriptor.withDesign(.rounded),
           let font = NSFont(descriptor: rounded, size: size) {
            return font
        }
        return base
    }

    static func textAttributes(size: CGFloat, color: CGColor) -> [NSAttributedString.Key: Any] {
        [.font: font(size: size), .foregroundColor: NSColor(cgColor: color) ?? NSColor.systemRed]
    }

    static func textSize(_ string: String, fontSize: CGFloat) -> CGSize {
        let sample = string.isEmpty ? " " : string
        let size = NSAttributedString(
            string: sample,
            attributes: textAttributes(size: fontSize, color: CGColor(gray: 0, alpha: 1))
        ).size()
        return CGSize(width: ceil(size.width), height: ceil(size.height))
    }

    /// shadowScale is the number of screen points per image pixel
    /// (Quartz shadows don't scale with the context).
    static func draw(_ annotation: Annotation, in context: CGContext, shadowScale: CGFloat) {
        context.saveGState()
        defer { context.restoreGState() }

        let width = annotation.width
        context.setStrokeColor(annotation.color)
        context.setFillColor(annotation.color)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        // Soft shadow around the shape, visible on both light and dark backgrounds.
        let shadowBlur = annotation.isText ? width * 0.18 : width * 1.1
        context.setShadow(offset: .zero, blur: shadowBlur * shadowScale, color: CGColor(gray: 0, alpha: 0.32))

        switch annotation.shape {
        case .blur:
            return
        case let .rect(raw):
            let rect = raw.standardized
            let radius = min(width * 1.6, rect.width / 2, rect.height / 2)
            context.addPath(CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil))
            context.strokePath()
        case let .pen(points):
            context.addPath(smoothPath(points))
            context.strokePath()
        case let .arrow(from, to):
            drawArrow(from: from, to: to, width: width, in: context)
        case let .text(origin, string):
            guard !string.isEmpty else { return }
            let attributed = NSAttributedString(
                string: string,
                attributes: textAttributes(size: width, color: annotation.color)
            )
            NSGraphicsContext.saveGraphicsState()
            NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
            attributed.draw(at: origin)
            NSGraphicsContext.restoreGraphicsState()
        }
    }

    private static func drawArrow(from: CGPoint, to: CGPoint, width: CGFloat, in context: CGContext) {
        let dx = to.x - from.x
        let dy = to.y - from.y
        let length = hypot(dx, dy)
        guard length > 0.5 else { return }
        let ux = dx / length
        let uy = dy / length
        let head = min(width * 4.2 + 4, length * 0.7)
        let halfBase = head * 0.58

        // The line ends inside the arrowhead so it doesn't stick out of the tip.
        let shaftEnd = CGPoint(x: to.x - ux * head * 0.7, y: to.y - uy * head * 0.7)
        let shaft = CGMutablePath()
        shaft.move(to: from)
        shaft.addLine(to: shaftEnd)

        let back = CGPoint(x: to.x - ux * head, y: to.y - uy * head)
        let left = CGPoint(x: back.x - uy * halfBase, y: back.y + ux * halfBase)
        let right = CGPoint(x: back.x + uy * halfBase, y: back.y - ux * halfBase)
        let tip = CGMutablePath()
        tip.move(to: to)
        tip.addLine(to: left)
        tip.addLine(to: right)
        tip.closeSubpath()

        // Line and arrowhead share one layer so the shadow isn't doubled.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.addPath(shaft)
        context.strokePath()
        context.setLineWidth(max(1, width * 0.5))
        context.addPath(tip)
        context.drawPath(using: .fillStroke)
        context.endTransparencyLayer()
    }

    /// Smooth line through the points (segment midpoints + quadratic curves).
    static func smoothPath(_ points: [CGPoint]) -> CGPath {
        let path = CGMutablePath()
        guard let first = points.first else { return path }
        path.move(to: first)
        if points.count == 1 {
            path.addLine(to: first)
            return path
        }
        if points.count == 2 {
            path.addLine(to: points[1])
            return path
        }
        for index in 1..<(points.count - 1) {
            let current = points[index]
            let next = points[index + 1]
            let mid = CGPoint(x: (current.x + next.x) / 2, y: (current.y + next.y) / 2)
            path.addQuadCurve(to: mid, control: current)
        }
        path.addLine(to: points[points.count - 1])
        return path
    }

    /// Selection frame for a blur while the mouse is dragging.
    static func drawMarquee(_ raw: CGRect, scale: CGFloat, in context: CGContext) {
        let rect = raw.standardized
        guard scale > 0 else { return }
        context.saveGState()
        defer { context.restoreGState() }
        context.setFillColor(CGColor(gray: 1, alpha: 0.16))
        context.fill(rect)
        context.setLineWidth(1.5 / scale)
        context.setStrokeColor(CGColor(gray: 0, alpha: 0.45))
        context.stroke(rect)
        context.setLineDash(phase: 0, lengths: [6 / scale, 4 / scale])
        context.setStrokeColor(CGColor(gray: 1, alpha: 0.95))
        context.stroke(rect)
    }

    /// A rendered blur patch. The context has the Y axis pointing down, so the image is flipped.
    static func drawPatch(_ image: CGImage, at rect: CGRect, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
    }

    /// Frame around the selected edit.
    static func drawSelection(_ bounds: CGRect, color: CGColor, scale: CGFloat, in context: CGContext) {
        guard scale > 0 else { return }
        let rect = bounds.insetBy(dx: -5 / scale, dy: -5 / scale)
        let radius = 4 / scale
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        context.saveGState()
        defer { context.restoreGState() }
        context.addPath(path)
        context.setFillColor(color.copy(alpha: 0.08) ?? color)
        context.fillPath()
        context.addPath(path)
        context.setStrokeColor(color)
        context.setLineWidth(1.5 / scale)
        context.setLineDash(phase: 0, lengths: [5 / scale, 3 / scale])
        context.strokePath()
    }

    /// Crop: dimmed surroundings, thirds grid, corner handles.
    static func drawCropOverlay(_ raw: CGRect, bounds: CGRect, scale: CGFloat, in context: CGContext) {
        guard scale > 0 else { return }
        let rect = raw.standardized
        context.saveGState()
        defer { context.restoreGState() }

        let shade = CGMutablePath()
        shade.addRect(bounds)
        shade.addRect(rect)
        context.addPath(shade)
        context.setFillColor(CGColor(gray: 0, alpha: 0.55))
        context.fillPath(using: .evenOdd)

        context.setStrokeColor(CGColor(gray: 1, alpha: 0.35))
        context.setLineWidth(1 / scale)
        for step in 1...2 {
            let x = rect.minX + rect.width * CGFloat(step) / 3
            let y = rect.minY + rect.height * CGFloat(step) / 3
            context.move(to: CGPoint(x: x, y: rect.minY))
            context.addLine(to: CGPoint(x: x, y: rect.maxY))
            context.move(to: CGPoint(x: rect.minX, y: y))
            context.addLine(to: CGPoint(x: rect.maxX, y: y))
        }
        context.strokePath()

        context.setStrokeColor(CGColor(gray: 1, alpha: 0.9))
        context.setLineWidth(1 / scale)
        context.stroke(rect)

        let arm = min(22 / scale, rect.width / 3, rect.height / 3)
        let thick = 4 / scale
        let inset = thick / 2
        context.setLineWidth(thick)
        context.setLineCap(.round)
        context.setStrokeColor(CGColor(gray: 1, alpha: 1))
        let corners: [(CGPoint, CGFloat, CGFloat)] = [
            (CGPoint(x: rect.minX + inset, y: rect.minY + inset), 1, 1),
            (CGPoint(x: rect.maxX - inset, y: rect.minY + inset), -1, 1),
            (CGPoint(x: rect.minX + inset, y: rect.maxY - inset), 1, -1),
            (CGPoint(x: rect.maxX - inset, y: rect.maxY - inset), -1, -1),
        ]
        for (corner, sx, sy) in corners {
            context.move(to: CGPoint(x: corner.x + arm * sx, y: corner.y))
            context.addLine(to: corner)
            context.addLine(to: CGPoint(x: corner.x, y: corner.y + arm * sy))
        }
        context.strokePath()
    }
}
