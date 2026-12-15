import AppKit
import Observation

/// Готовый кусочек размытия для превью.
struct BlurPatch {
    struct Key: Equatable {
        let rect: CGRect
        let kind: BlurKind
        let strength: Double
    }

    let key: Key
    let image: CGImage
    /// Где лежит кусочек (пиксели картинки, ось Y вниз).
    let rect: CGRect
}

/// Состояние окна редактора одного скрина.
@MainActor
@Observable
final class EditorModel {
    let item: HistoryItem
    /// Исходник без правок (если скрин уже правили — оригинал из резервной копии).
    let base: CGImage
    let baseImage: NSImage
    let properties: [CFString: Any]
    /// Размер в пикселях.
    let pixelSize: CGSize
    /// Пикселей в одной точке экрана (2 на Retina).
    let density: CGFloat
    /// «Единица» толщины: на Retina-скрине линии вдвое толще в пикселях,
    /// на огромных картинках — пропорционально размеру.
    let unit: CGFloat

    var annotations: [Annotation]
    var redoStack: [Annotation] = []
    /// То, что рисуется прямо сейчас.
    var draft: Annotation?
    var background: BeautyStyle? {
        didSet { if oldValue != background { dirty = true } }
    }
    /// Готовые кусочки размытия по id правки.
    var patches: [UUID: BlurPatch] = [:]
    var saving = false
    var errorText: String?
    /// Есть несохранённые изменения.
    var dirty = false

    var tool: EditorTool {
        didSet { UserDefaults.standard.set(tool.rawValue, forKey: "editorTool") }
    }
    var ink: InkColor {
        didSet { UserDefaults.standard.set(ink.rawValue, forKey: "editorInk") }
    }
    var inkWidth: InkWidth {
        didSet { UserDefaults.standard.set(inkWidth.rawValue, forKey: "editorWidth") }
    }
    var blurKind: BlurKind {
        didSet {
            UserDefaults.standard.set(blurKind.rawValue, forKey: "editorBlurKind")
            updateLastBlur()
        }
    }
    var blurStrength: Double {
        didSet {
            UserDefaults.standard.set(blurStrength, forKey: "editorBlurStrength")
            updateLastBlur()
        }
    }

    /// Размер в точках экрана.
    var pointSize: CGSize { CGSize(width: pixelSize.width / density, height: pixelSize.height / density) }
    var canUndo: Bool { !annotations.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var document: EditDocument { EditDocument(annotations: annotations, background: background) }

    @ObservationIgnored private var dragStart: CGPoint = .zero
    /// Только что нарисованное размытие можно донастроить ползунком.
    @ObservationIgnored private var lastBlurEditable = false
    @ObservationIgnored private var rendering = false
    @ObservationIgnored private var renderAgain = false

    init?(item: HistoryItem) {
        // Скрин уже правили — открываем оригинал и прошлые правки, их можно менять.
        let previous: EditDocument?
        let sourceURL: URL
        if let original = EditBackup.originalURL(item.id), let saved = EditBackup.loadDocument(item.id) {
            previous = saved
            sourceURL = original
        } else {
            previous = nil
            sourceURL = item.currentURL
        }
        guard let loaded = EditorRenderer.load(sourceURL) else { return nil }

        self.item = item
        base = loaded.image
        properties = loaded.properties

        let width = CGFloat(loaded.image.width)
        let height = CGFloat(loaded.image.height)
        pixelSize = CGSize(width: width, height: height)
        let dpi = (loaded.properties[kCGImagePropertyDPIWidth] as? NSNumber)?.doubleValue ?? 72
        density = max(1, CGFloat(dpi) / 72)
        unit = max(density, min(width, height) / 900)
        baseImage = NSImage(cgImage: loaded.image, size: CGSize(width: width / density, height: height / density))

        annotations = previous?.annotations ?? []
        background = previous?.background

        let defaults = UserDefaults.standard
        tool = EditorTool(rawValue: defaults.string(forKey: "editorTool") ?? "") ?? .blur
        ink = InkColor(rawValue: defaults.string(forKey: "editorInk") ?? "") ?? .red
        inkWidth = InkWidth(rawValue: defaults.integer(forKey: "editorWidth")) ?? .medium
        blurKind = BlurKind(rawValue: defaults.string(forKey: "editorBlurKind") ?? "") ?? .blur
        blurStrength = defaults.object(forKey: "editorBlurStrength") as? Double ?? 0.85

        refreshPatches()
    }

    // MARK: Рисование (координаты — пиксели картинки)

    func begin(at point: CGPoint) {
        dragStart = point
        let shape: Annotation.Shape
        switch tool {
        case .blur: shape = .blur(CGRect(origin: point, size: .zero), blurKind, blurStrength)
        case .arrow: shape = .arrow(point, point)
        case .pen: shape = .pen([point])
        case .rect: shape = .rect(CGRect(origin: point, size: .zero))
        }
        draft = Annotation(shape: shape, ink: ink, width: inkWidth.factor * unit)
    }

    func move(to point: CGPoint) {
        guard var current = draft else { return }
        // Shift: стрелка под углом, кратным 45°, рамка и размытие — квадратом.
        let shift = NSEvent.modifierFlags.contains(.shift)
        switch current.shape {
        case let .blur(_, kind, strength):
            current.shape = .blur(box(from: dragStart, to: point, square: shift), kind, strength)
        case let .arrow(start, _):
            current.shape = .arrow(start, shift ? snapped(from: start, to: point) : point)
        case var .pen(points):
            if let last = points.last, hypot(last.x - point.x, last.y - point.y) >= unit * 1.2 {
                points.append(point)
            }
            current.shape = .pen(points)
        case .rect:
            current.shape = .rect(box(from: dragStart, to: point, square: shift))
        }
        draft = current
    }

    func end() {
        guard let finished = draft else { return }
        draft = nil
        guard isMeaningful(finished) else { return }
        annotations.append(finished)
        redoStack.removeAll()
        dirty = true
        lastBlurEditable = finished.isBlur
        if finished.isBlur { refreshPatches() }
    }

    func undo() {
        guard let last = annotations.popLast() else { return }
        redoStack.append(last)
        dirty = true
        lastBlurEditable = false
    }

    func redo() {
        guard let last = redoStack.popLast() else { return }
        annotations.append(last)
        dirty = true
        lastBlurEditable = false
        if last.isBlur { refreshPatches() }
    }

    private func updateLastBlur() {
        guard lastBlurEditable, let index = annotations.indices.last,
              case let .blur(rect, _, _) = annotations[index].shape else { return }
        annotations[index].shape = .blur(rect, blurKind, blurStrength)
        dirty = true
        refreshPatches()
    }

    private func isMeaningful(_ annotation: Annotation) -> Bool {
        let minimum = unit * 3
        switch annotation.shape {
        case let .blur(rect, _, _), let .rect(rect):
            return abs(rect.width) >= minimum && abs(rect.height) >= minimum
        case let .arrow(from, to):
            return hypot(to.x - from.x, to.y - from.y) >= minimum * 2
        case .pen:
            return true
        }
    }

    private func box(from start: CGPoint, to end: CGPoint, square: Bool) -> CGRect {
        var dx = end.x - start.x
        var dy = end.y - start.y
        if square {
            let side = max(abs(dx), abs(dy))
            dx = dx < 0 ? -side : side
            dy = dy < 0 ? -side : side
        }
        return CGRect(x: start.x, y: start.y, width: dx, height: dy).standardized
    }

    private func snapped(from start: CGPoint, to end: CGPoint) -> CGPoint {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        let step = Double.pi / 4
        let angle = (atan2(Double(dy), Double(dx)) / step).rounded() * step
        return CGPoint(x: start.x + length * CGFloat(cos(angle)), y: start.y + length * CGFloat(sin(angle)))
    }

    // MARK: Превью размытий

    /// Считает только изменившиеся области и не больше одного расчёта за раз:
    /// пока идёт расчёт, новые движения ползунка просто запоминаются,
    /// а потом считается последнее состояние. Мак не греется.
    private func refreshPatches() {
        if rendering {
            renderAgain = true
            return
        }
        var jobs: [(UUID, BlurPatch.Key)] = []
        for annotation in annotations {
            guard case let .blur(rect, kind, strength) = annotation.shape else { continue }
            let key = BlurPatch.Key(rect: rect.standardized, kind: kind, strength: strength)
            if patches[annotation.id]?.key != key {
                jobs.append((annotation.id, key))
            }
        }
        guard !jobs.isEmpty else { return }

        rendering = true
        let input = Unchecked(value: (base, jobs))
        let unit = self.unit
        Task {
            let output = await Task.detached(priority: .userInitiated) { () -> Unchecked<[(UUID, BlurPatch)]> in
                let (image, work) = input.value
                var made: [(UUID, BlurPatch)] = []
                for (id, key) in work {
                    if let patch = EditorRenderer.blurPatch(
                        of: image, rect: key.rect, kind: key.kind, strength: key.strength, unit: unit
                    ) {
                        made.append((id, BlurPatch(key: key, image: patch.image, rect: patch.rect)))
                    }
                }
                return Unchecked(value: made)
            }.value
            for (id, patch) in output.value {
                self.patches[id] = patch
            }
            self.rendering = false
            if self.renderAgain {
                self.renderAgain = false
                self.refreshPatches()
            }
        }
    }
}
