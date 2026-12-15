import CoreGraphics
import Foundation

/// Инструменты редактора.
enum EditorTool: String, CaseIterable, Identifiable {
    case blur, arrow, pen, rect

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blur: return "Скрыть"
        case .arrow: return "Стрелка"
        case .pen: return "Карандаш"
        case .rect: return "Рамка"
        }
    }

    var symbol: String {
        switch self {
        case .blur: return "eye.slash"
        case .arrow: return "arrow.up.right"
        case .pen: return "pencil.tip"
        case .rect: return "rectangle"
        }
    }

    /// Клавиша без модификаторов.
    var key: Character {
        switch self {
        case .blur: return "b"
        case .arrow: return "a"
        case .pen: return "p"
        case .rect: return "r"
        }
    }
}

/// Как скрывать область.
enum BlurKind: String, CaseIterable, Identifiable, Codable {
    case blur, pixelate

    var id: String { rawValue }

    var title: String {
        switch self {
        case .blur: return "Размытие"
        case .pixelate: return "Пиксели"
        }
    }
}

/// Цвета для стрелок, рамок и карандаша.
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
        case .red: return "Красный"
        case .orange: return "Оранжевый"
        case .yellow: return "Жёлтый"
        case .green: return "Зелёный"
        case .blue: return "Синий"
        case .white: return "Белый"
        case .black: return "Чёрный"
        }
    }
}

/// Толщина линии.
enum InkWidth: Int, CaseIterable, Identifiable {
    case thin = 1, medium, thick

    var id: Int { rawValue }

    /// Во сколько «единиц» картинки (см. EditorModel.unit).
    var factor: CGFloat {
        switch self {
        case .thin: return 2.5
        case .medium: return 4
        case .thick: return 7
        }
    }

    /// Размер точки-образца на панели.
    var dot: CGFloat {
        switch self {
        case .thin: return 5
        case .medium: return 8
        case .thick: return 12
        }
    }

    var title: String {
        switch self {
        case .thin: return "Тонкая"
        case .medium: return "Средняя"
        case .thick: return "Толстая"
        }
    }
}

/// Одна правка. Координаты — пиксели картинки, начало в левом верхнем углу.
struct Annotation: Identifiable, Codable {
    enum Shape: Codable {
        /// Область, сила 0…1.
        case blur(CGRect, BlurKind, Double)
        case arrow(CGPoint, CGPoint)
        case pen([CGPoint])
        case rect(CGRect)
    }

    var id = UUID()
    var shape: Shape
    var ink: InkColor
    /// Толщина линии в пикселях картинки.
    var width: CGFloat

    var color: CGColor { ink.cgColor }

    var isBlur: Bool {
        if case .blur = shape { return true }
        return false
    }
}

/// Рисует стрелки, рамки и линии. Контекст — в пикселях картинки, ось Y вниз.
enum AnnotationPainter {
    /// shadowScale — сколько точек экрана в одном пикселе картинки
    /// (тени в Quartz не масштабируются вместе с контекстом).
    static func draw(_ annotation: Annotation, in context: CGContext, shadowScale: CGFloat) {
        context.saveGState()
        defer { context.restoreGState() }

        let width = annotation.width
        context.setStrokeColor(annotation.color)
        context.setFillColor(annotation.color)
        context.setLineWidth(width)
        context.setLineCap(.round)
        context.setLineJoin(.round)
        // Мягкая тень вокруг — линия видна и на светлом, и на тёмном.
        context.setShadow(offset: .zero, blur: width * 1.1 * shadowScale, color: CGColor(gray: 0, alpha: 0.32))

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

        // Линия заканчивается внутри наконечника, чтобы не торчала из острия.
        let shaftEnd = CGPoint(x: to.x - ux * head * 0.7, y: to.y - uy * head * 0.7)
        let shape = CGMutablePath()
        shape.move(to: from)
        shape.addLine(to: shaftEnd)

        let back = CGPoint(x: to.x - ux * head, y: to.y - uy * head)
        let left = CGPoint(x: back.x - uy * halfBase, y: back.y + ux * halfBase)
        let right = CGPoint(x: back.x + uy * halfBase, y: back.y - ux * halfBase)
        let tip = CGMutablePath()
        tip.move(to: to)
        tip.addLine(to: left)
        tip.addLine(to: right)
        tip.closeSubpath()

        // Линия и наконечник — одним слоем, чтобы тень не двоилась.
        context.beginTransparencyLayer(auxiliaryInfo: nil)
        context.addPath(shape)
        context.strokePath()
        context.setLineWidth(max(1, width * 0.5))
        context.addPath(tip)
        context.drawPath(using: .fillStroke)
        context.endTransparencyLayer()
    }

    /// Плавная линия через точки (середины отрезков + квадратичные кривые).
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
}

extension AnnotationPainter {
    /// Рамка выделения для размытия, пока тянешь мышь.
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
}

extension AnnotationPainter {
    /// Готовый кусочек размытия. Контекст с осью Y вниз — картинку переворачиваем.
    static func drawPatch(_ image: CGImage, at rect: CGRect, in context: CGContext) {
        context.saveGState()
        defer { context.restoreGState() }
        context.translateBy(x: rect.minX, y: rect.maxY)
        context.scaleBy(x: 1, y: -1)
        context.draw(image, in: CGRect(origin: .zero, size: rect.size))
    }
}
