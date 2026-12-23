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

/// Текст, который сейчас печатают.
struct TextEditing: Equatable {
    /// nil — новый текст.
    var id: UUID?
    var point: CGPoint
    var ink: InkColor
    /// Размер шрифта в пикселях картинки.
    var size: CGFloat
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

    // Документ.
    var annotations: [Annotation]
    var background: BeautyStyle?
    var crop: CGRect?

    // История для ⌘Z: снимки документа.
    var undoStack: [EditDocument] = []
    var redoStack: [EditDocument] = []

    /// То, что рисуется прямо сейчас.
    var draft: Annotation?
    var selectedID: UUID? = nil {
        didSet { if oldValue != selectedID { styleEditStarted = false } }
    }
    var textEditing: TextEditing?
    var textDraft = ""
    /// Рамка обрезки, пока включён инструмент «Обрезка».
    var cropDraft: CGRect?

    /// Готовые кусочки размытия по id правки.
    var patches: [UUID: BlurPatch] = [:]
    var saving = false
    var errorText: Phrase?
    /// Есть несохранённые изменения.
    var dirty = false
    /// То же, но с учётом недописанного текста и непринятой обрезки.
    var hasUnsavedWork: Bool {
        dirty
            || (isTyping && !textDraft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            || (tool == .crop && cropDraft != nil && cropDraft != (crop ?? fullRect))
    }

    var tool: EditorTool {
        didSet { toolChanged(from: oldValue) }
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
            if !syncing { updateBlurTarget() }
        }
    }
    var blurStrength: Double {
        didSet {
            UserDefaults.standard.set(blurStrength, forKey: "editorBlurStrength")
            if !syncing { updateBlurTarget() }
        }
    }

    var fullRect: CGRect { CGRect(origin: .zero, size: pixelSize) }
    /// Что видно на холсте: при обрезке — всё, иначе обрезанная часть.
    var visibleRect: CGRect { tool == .crop ? fullRect : (crop ?? fullRect) }
    /// Размер результата в точках экрана.
    var pointSize: CGSize {
        let size = (crop ?? fullRect).size
        return CGSize(width: size.width / density, height: size.height / density)
    }
    var isTyping: Bool { textEditing != nil }
    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }
    var selected: Annotation? {
        guard let selectedID else { return nil }
        return annotations.first { $0.id == selectedID }
    }
    var document: EditDocument {
        EditDocument(annotations: annotations, background: background, crop: crop)
    }

    @ObservationIgnored private var dragging = false
    @ObservationIgnored private var dragStart: CGPoint = .zero
    @ObservationIgnored private var lastPoint: CGPoint = .zero
    /// Только что нарисованное размытие можно донастроить ползунком.
    @ObservationIgnored private var lastBlurEditable = false
    /// Перетаскивание выбранной правки: снимок для ⌘Z сохраняется при первом сдвиге.
    @ObservationIgnored private var movingSnapshot: EditDocument?
    /// Первый сдвиг при перетаскивании уже записан в историю.
    @ObservationIgnored private var moveRecorded = false
    /// Ползунок для выбранного размытия: один шаг ⌘Z на всю подстройку.
    @ObservationIgnored private var styleEditStarted = false
    /// Подстановка значений выбранной правки в панель — без побочных эффектов.
    @ObservationIgnored private var syncing = false
    @ObservationIgnored private var cropDrag: CropDrag = .none
    @ObservationIgnored private var cropBeforeDrag: CGRect?
    @ObservationIgnored private var toolBeforeCrop: EditorTool = .select
    @ObservationIgnored private var rendering = false
    @ObservationIgnored private var renderAgain = false

    private enum CropDrag {
        case none
        case create
        case move(CGRect)
        /// left, right, top, bottom, исходная рамка.
        case resize(Bool, Bool, Bool, Bool, CGRect)
    }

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
        crop = previous?.crop

        let defaults = UserDefaults.standard
        let savedTool = EditorTool(rawValue: defaults.string(forKey: "editorTool") ?? "") ?? .blur
        tool = savedTool == .crop ? .blur : savedTool
        ink = InkColor(rawValue: defaults.string(forKey: "editorInk") ?? "") ?? .red
        inkWidth = InkWidth(rawValue: defaults.integer(forKey: "editorWidth")) ?? .medium
        blurKind = BlurKind(rawValue: defaults.string(forKey: "editorBlurKind") ?? "") ?? .blur
        blurStrength = defaults.object(forKey: "editorBlurStrength") as? Double ?? 0.85

        EditorRenderer.beginSession()
        refreshPatches()
    }

    deinit {
        EditorRenderer.endSession()
    }

    // MARK: Найти личное

    /// Идёт поиск личного на скрине.
    var findingPrivate = false

    /// Добавляет размытия поверх номеров карт и телефонов, почт, сумм и токенов.
    /// Это обычные правки: их можно подвинуть, удалить или отменить ⌘Z.
    func addPrivateBlurs() {
        guard !findingPrivate else { return }
        if isTyping { commitText() }
        findingPrivate = true
        errorText = nil
        let input = Unchecked(value: base)
        let size = pixelSize
        Task {
            let rects = await Task.detached(priority: .userInitiated) {
                Redactor.sensitiveRects(in: input.value, pixelSize: size)
            }.value
            findingPrivate = false
            let existing: [CGRect] = annotations.compactMap { annotation in
                if case let .blur(rect, _, _) = annotation.shape { return rect.standardized }
                return nil
            }
            let fresh = rects.filter { rect in
                !existing.contains { $0.contains(CGPoint(x: rect.midX, y: rect.midY)) }
            }
            guard !fresh.isEmpty else {
                errorText = existing.isEmpty
                    ? Phrase("Личного не нашёл — ничего не скрыто", "No private info found — nothing was hidden")
                    : Phrase("Всё личное уже скрыто", "All private info is already hidden")
                return
            }
            pushUndo()
            for rect in fresh {
                annotations.append(Annotation(shape: .blur(rect, .blur, 1), ink: .black, width: unit * 4))
            }
            refreshPatches()
        }
    }

    // MARK: История

    private func pushUndo() {
        undoStack.append(document)
        if undoStack.count > 200 { undoStack.removeFirst() }
        redoStack.removeAll()
        dirty = true
    }

    private func restore(_ snapshot: EditDocument) {
        annotations = snapshot.annotations
        background = snapshot.background
        crop = snapshot.crop
        if tool == .crop { cropDraft = crop ?? fullRect }
        selectedID = nil
        lastBlurEditable = false
        dirty = true
        refreshPatches()
    }

    func undo() {
        if isTyping { commitText() }
        guard let previous = undoStack.popLast() else { return }
        redoStack.append(document)
        restore(previous)
    }

    func redo() {
        guard let next = redoStack.popLast() else { return }
        undoStack.append(document)
        restore(next)
    }

    // MARK: Панель

    private func toolChanged(from old: EditorTool) {
        if isTyping { commitText() }
        if old == .crop && tool != .crop { applyCropDraft() }
        if tool == .crop {
            if old != .crop { toolBeforeCrop = old }
            cropDraft = crop ?? fullRect
        } else {
            UserDefaults.standard.set(tool.rawValue, forKey: "editorTool")
        }
        if tool != .select { selectedID = nil }
        lastBlurEditable = false
    }

    func chooseInk(_ color: InkColor) {
        ink = color
        if isTyping {
            textEditing?.ink = color
            return
        }
        guard let index = selectedIndex, !annotations[index].isBlur, annotations[index].ink != color else { return }
        pushUndo()
        annotations[index].ink = color
    }

    func chooseWidth(_ width: InkWidth) {
        inkWidth = width
        if isTyping {
            textEditing?.size = width.textFactor * unit
            return
        }
        guard let index = selectedIndex, !annotations[index].isBlur else { return }
        let value = annotations[index].isText ? width.textFactor * unit : width.factor * unit
        guard annotations[index].width != value else { return }
        pushUndo()
        annotations[index].width = value
    }

    func setBackground(_ style: BeautyStyle?) {
        guard style != background else { return }
        pushUndo()
        background = style
    }

    /// Выбор инструмента на нелатинской раскладке («и» вместо B).
    /// Латинские буквы обрабатывают сами кнопки панели.
    func handleToolKey(_ event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        guard modifiers.isEmpty, !isTyping,
              let character = event.charactersIgnoringModifiers?.unicodeScalars.first, !character.isASCII,
              character.properties.isAlphabetic,
              let match = EditorTool.allCases.first(where: { $0.keyCode == event.keyCode }) else { return false }
        tool = match
        return true
    }

    func deleteSelected() {
        guard let index = selectedIndex else { return }
        pushUndo()
        annotations.remove(at: index)
        selectedID = nil
    }

    private var selectedIndex: Int? {
        guard let selectedID else { return nil }
        return annotations.firstIndex { $0.id == selectedID }
    }

    /// Ползунок и «Размытие/Пиксели» меняют выбранное размытие или только что нарисованное.
    private func updateBlurTarget() {
        if tool == .select, let index = selectedIndex, case let .blur(rect, _, _) = annotations[index].shape {
            if !styleEditStarted {
                pushUndo()
                styleEditStarted = true
            }
            annotations[index].shape = .blur(rect, blurKind, blurStrength)
            refreshPatches()
            return
        }
        guard lastBlurEditable, let index = annotations.indices.last,
              case let .blur(rect, _, _) = annotations[index].shape else { return }
        annotations[index].shape = .blur(rect, blurKind, blurStrength)
        dirty = true
        refreshPatches()
    }

    private func select(_ annotation: Annotation?) {
        selectedID = annotation?.id
        guard let annotation, case let .blur(_, kind, strength) = annotation.shape else { return }
        syncing = true
        blurKind = kind
        blurStrength = strength
        syncing = false
    }

    // MARK: Мышь (координаты — пиксели картинки)

    /// tolerance — запас попадания в пикселях картинки (≈ 8 точек экрана).
    func drag(at point: CGPoint, start: CGPoint, tolerance: CGFloat) {
        if !dragging {
            dragging = true
            pointerDown(at: start, tolerance: tolerance)
        }
        pointerMoved(to: point)
    }

    func dragEnded() {
        dragging = false
        pointerUp()
    }

    private func pointerDown(at point: CGPoint, tolerance: CGFloat) {
        dragStart = point
        lastPoint = point
        movingSnapshot = nil

        if isTyping {
            commitText()
            if tool == .text { return }
        }

        switch tool {
        case .select:
            let hit = annotations.reversed().first { $0.hitTest(point, tolerance: tolerance) }
            select(hit)
            if let hit, hit.isText, (NSApp.currentEvent?.clickCount ?? 1) >= 2 {
                startEditing(hit)
                return
            }
            if hit != nil { movingSnapshot = document }
        case .text:
            if let hit = annotations.reversed().first(where: { $0.isText && $0.hitTest(point, tolerance: tolerance) }) {
                startEditing(hit)
            } else {
                let size = inkWidth.textFactor * unit
                textEditing = TextEditing(
                    id: nil,
                    point: CGPoint(x: point.x, y: max(0, point.y - size * 0.6)),
                    ink: ink,
                    size: size
                )
                textDraft = ""
            }
        case .crop:
            cropBeforeDrag = cropDraft
            cropDrag = cropDragMode(at: point, tolerance: tolerance)
        case .blur:
            draft = Annotation(shape: .blur(CGRect(origin: point, size: .zero), blurKind, blurStrength),
                               ink: ink, width: 0)
        case .arrow:
            draft = Annotation(shape: .arrow(point, point), ink: ink, width: inkWidth.factor * unit)
        case .pen:
            draft = Annotation(shape: .pen([point]), ink: ink, width: inkWidth.factor * unit)
        case .rect:
            draft = Annotation(shape: .rect(CGRect(origin: point, size: .zero)), ink: ink, width: inkWidth.factor * unit)
        }
    }

    private func pointerMoved(to point: CGPoint) {
        defer { lastPoint = point }
        // Shift: стрелка под углом, кратным 45°, рамка, размытие и обрезка — квадратом.
        let shift = NSEvent.modifierFlags.contains(.shift)

        switch tool {
        case .select:
            guard let index = selectedIndex, let snapshot = movingSnapshot else { return }
            let delta = CGVector(dx: point.x - lastPoint.x, dy: point.y - lastPoint.y)
            guard delta.dx != 0 || delta.dy != 0 else { return }
            // Снимок «до» записываем один раз — на всё перетаскивание один шаг ⌘Z.
            if !moveRecorded {
                undoStack.append(snapshot)
                redoStack.removeAll()
                dirty = true
                moveRecorded = true
            }
            annotations[index].shape = annotations[index].shape.offset(by: delta)
            if annotations[index].isBlur { refreshPatches() }
        case .text:
            return
        case .crop:
            updateCrop(to: point, square: shift)
        default:
            guard var current = draft else { return }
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
            case .text:
                break
            }
            draft = current
        }
    }

    private func pointerUp() {
        switch tool {
        case .select:
            movingSnapshot = nil
            moveRecorded = false
        case .crop:
            cropDrag = .none
            if let rect = cropDraft, rect.width < unit * 12 || rect.height < unit * 12 {
                cropDraft = cropBeforeDrag ?? crop ?? fullRect
            }
        case .text:
            return
        default:
            guard let finished = draft else { return }
            draft = nil
            guard isMeaningful(finished) else { return }
            pushUndo()
            annotations.append(finished)
            lastBlurEditable = finished.isBlur
            if finished.isBlur { refreshPatches() }
        }
    }

    // MARK: Текст

    private func startEditing(_ annotation: Annotation) {
        guard case let .text(origin, string) = annotation.shape else { return }
        textEditing = TextEditing(id: annotation.id, point: origin, ink: annotation.ink, size: annotation.width)
        textDraft = string
        selectedID = nil
    }

    func commitText() {
        guard let editing = textEditing else { return }
        textEditing = nil
        let text = textDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        textDraft = ""

        if let id = editing.id, let index = annotations.firstIndex(where: { $0.id == id }) {
            if text.isEmpty {
                pushUndo()
                annotations.remove(at: index)
                return
            }
            let current = annotations[index]
            if case let .text(_, old) = current.shape, old == text,
               current.ink == editing.ink, current.width == editing.size {
                return
            }
            pushUndo()
            annotations[index].shape = .text(editing.point, text)
            annotations[index].ink = editing.ink
            annotations[index].width = editing.size
        } else if !text.isEmpty {
            pushUndo()
            annotations.append(Annotation(shape: .text(editing.point, text), ink: editing.ink, width: editing.size))
        }
    }

    // MARK: Обрезка

    private func cropDragMode(at point: CGPoint, tolerance: CGFloat) -> CropDrag {
        guard let rect = cropDraft?.standardized else { return .create }
        let reach = tolerance * 1.6
        let withinX = point.x >= rect.minX - reach && point.x <= rect.maxX + reach
        let withinY = point.y >= rect.minY - reach && point.y <= rect.maxY + reach
        let left = abs(point.x - rect.minX) <= reach && withinY
        let right = !left && abs(point.x - rect.maxX) <= reach && withinY
        let top = abs(point.y - rect.minY) <= reach && withinX
        let bottom = !top && abs(point.y - rect.maxY) <= reach && withinX
        if left || right || top || bottom {
            return .resize(left, right, top, bottom, rect)
        }
        if rect.contains(point) { return .move(rect) }
        return .create
    }

    private func updateCrop(to point: CGPoint, square: Bool) {
        let minimum = unit * 12
        switch cropDrag {
        case .none:
            return
        case .create:
            cropDraft = box(from: dragStart, to: point, square: square).intersection(fullRect)
        case let .move(rect):
            var moved = rect.offsetBy(dx: point.x - dragStart.x, dy: point.y - dragStart.y)
            moved.origin.x = min(max(moved.minX, 0), pixelSize.width - moved.width)
            moved.origin.y = min(max(moved.minY, 0), pixelSize.height - moved.height)
            cropDraft = moved
        case let .resize(left, right, top, bottom, rect):
            let x = min(max(point.x, 0), pixelSize.width)
            let y = min(max(point.y, 0), pixelSize.height)
            var minX = rect.minX, maxX = rect.maxX, minY = rect.minY, maxY = rect.maxY
            if left { minX = min(x, maxX - minimum) }
            if right { maxX = max(x, minX + minimum) }
            if top { minY = min(y, maxY - minimum) }
            if bottom { maxY = max(y, minY + minimum) }
            cropDraft = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
        }
    }

    /// Применяет рамку обрезки (при выходе из инструмента).
    private func applyCropDraft() {
        guard let draftRect = cropDraft else { return }
        cropDraft = nil
        let rect = draftRect.standardized.intersection(fullRect).integral
        let whole = rect.isNull || rect.width < 4 || rect.height < 4
            || (abs(rect.width - pixelSize.width) < 1 && abs(rect.height - pixelSize.height) < 1)
        let newCrop: CGRect? = whole ? nil : rect
        guard newCrop != crop else { return }
        pushUndo()
        crop = newCrop
    }

    /// «Обрезать» — применить и вернуться к прежнему инструменту.
    func finishCrop() {
        tool = toolBeforeCrop == .crop ? .select : toolBeforeCrop
    }

    /// Esc в режиме обрезки — выйти без изменений.
    func cancelCrop() {
        cropDraft = crop ?? fullRect
        finishCrop()
    }

    func resetCrop() {
        cropDraft = fullRect
    }

    /// Перед сохранением: дописать текст, применить обрезку.
    func prepareForSave() {
        if isTyping { commitText() }
        if tool == .crop {
            applyCropDraft()
            cropDraft = crop ?? fullRect
        }
    }

    // MARK: Помощники

    private func isMeaningful(_ annotation: Annotation) -> Bool {
        let minimum = unit * 3
        switch annotation.shape {
        case let .blur(rect, _, _), let .rect(rect):
            return abs(rect.width) >= minimum && abs(rect.height) >= minimum
        case let .arrow(from, to):
            return hypot(to.x - from.x, to.y - from.y) >= minimum * 2
        case .pen:
            return true
        case let .text(_, string):
            return !string.isEmpty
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
    /// пока идёт расчёт, новые изменения просто запоминаются,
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
