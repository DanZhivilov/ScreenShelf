import AppKit
import Observation

/// A rendered blur patch for the preview.
struct BlurPatch {
    struct Key: Equatable {
        let rect: CGRect
        let kind: BlurKind
        let strength: Double
    }

    let key: Key
    let image: CGImage
    /// Where the patch goes (image pixels, Y axis down).
    let rect: CGRect
}

/// Text being typed right now.
struct TextEditing: Equatable {
    /// nil means new text.
    var id: UUID?
    var point: CGPoint
    var ink: InkColor
    /// Font size in image pixels.
    var size: CGFloat
}

/// State of the editor window for one screenshot.
@MainActor
@Observable
final class EditorModel {
    let item: HistoryItem
    /// Where the image and the edits came from. Changes only if the file changes under the editor.
    @ObservationIgnored private(set) var source: EditSource
    /// Source without edits (for an edited screenshot, the original from the backup).
    private(set) var base: CGImage
    private(set) var baseImage: NSImage
    private(set) var properties: [CFString: Any]
    /// Size in pixels.
    let pixelSize: CGSize
    /// Pixels per screen point (2 on Retina).
    let density: CGFloat
    /// Width "unit": on a Retina screenshot lines are twice as thick in pixels,
    /// on huge images they grow with the size.
    let unit: CGFloat

    // Document.
    var annotations: [Annotation]
    var background: BeautyStyle?
    var crop: CGRect?

    // History for ⌘Z: document snapshots.
    var undoStack: [EditDocument] = []
    var redoStack: [EditDocument] = []

    /// What is being drawn right now.
    var draft: Annotation?
    var selectedID: UUID? = nil {
        didSet { if oldValue != selectedID { styleEditStarted = false } }
    }
    var textEditing: TextEditing?
    var textDraft = ""
    /// Crop frame while the Crop tool is active.
    var cropDraft: CGRect?

    /// Rendered blur patches by edit id.
    var patches: [UUID: BlurPatch] = [:]
    var saving = false
    /// "Done" was pressed: it waits for the search for private info, then saves.
    private(set) var finishing: Task<Void, Never>?
    var isFinishing: Bool { finishing != nil }
    var errorText: Phrase?
    /// Not an error, just an answer: "No private info found".
    var note: Phrase?
    /// There are unsaved changes.
    var dirty = false
    /// Same, but including unfinished text and an unapplied crop.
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
    /// What the canvas shows: everything while cropping, otherwise the cropped part.
    var visibleRect: CGRect { tool == .crop ? fullRect : (crop ?? fullRect) }
    /// Result size in screen points.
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
    /// A blur that was just drawn can be adjusted with the slider.
    @ObservationIgnored private var lastBlurEditable = false
    /// Dragging the selected edit: the ⌘Z snapshot is saved on the first move.
    @ObservationIgnored private var movingSnapshot: EditDocument?
    /// The first move of this drag is already in the history.
    @ObservationIgnored private var moveRecorded = false
    /// Slider for the selected blur: one ⌘Z step for the whole adjustment.
    @ObservationIgnored private var styleEditStarted = false
    /// Copies the selected edit's values to the toolbar without side effects.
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
        /// left, right, top, bottom, original frame.
        case resize(Bool, Bool, Bool, Bool, CGRect)
    }

    init?(item: HistoryItem) {
        // Already edited: open the original with its previous edits, which stay changeable.
        // Changed by another app since then: open the file as it is now.
        guard let source = EditBackup.source(item.id, item.currentURL),
              let loaded = EditorRenderer.load(source.url) else { return nil }
        let previous = source.document

        self.item = item
        self.source = source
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

    // MARK: The file changed under the editor

    /// Moves the edits made in this window onto the new version of the file.
    /// false: they don't fit it (another size, or a crop or background that is already in the picture).
    func adopt(_ new: EditSource) -> Bool {
        let opened = source.document ?? EditDocument()
        guard let loaded = EditorRenderer.load(new.url),
              loaded.image.width == base.width, loaded.image.height == base.height,
              new.document != nil || (opened.crop == nil && opened.background == nil)
        else { return false }

        // Edits that were there when the window opened are either in the new picture or in its own edits.
        let before = Dictionary(opened.annotations.map { ($0.id, $0) }, uniquingKeysWith: { $1 })
        let now = Set(annotations.map(\.id))
        var merged = (new.document?.annotations ?? []).filter { before[$0.id] == nil || now.contains($0.id) }
        for annotation in annotations where before[annotation.id] != annotation {
            if let index = merged.firstIndex(where: { $0.id == annotation.id }) {
                merged[index] = annotation
            } else {
                merged.append(annotation)
            }
        }
        if let document = new.document {
            if crop == opened.crop { crop = document.crop }
            if background == opened.background { background = document.background }
        }
        annotations = merged
        source = new
        base = loaded.image
        properties = loaded.properties
        baseImage = NSImage(cgImage: base, size: baseImage.size)
        // Steps before this point belong to the old picture.
        undoStack = []
        redoStack = []
        selectedID = nil
        cropDraft = tool == .crop ? crop ?? fullRect : nil
        patches = [:]
        refreshPatches()
        dirty = true
        return true
    }

    // MARK: Find private info

    /// Searching the screenshot for private info.
    var findingPrivate: Bool { privateSearch != nil }
    private var privateSearch: Task<Bool, Never>?
    /// Tests answer instead of text recognition.
    @ObservationIgnored var searchForPrivate: @MainActor (CGImage, CGSize) async throws -> [PrivatePlace] = {
        try await Redactor.privatePlaces(in: $0, pixelSize: $1)
    }

    private var privatePlaces: [PrivatePlace] = []
    /// What was found and is covered now. If a cover was removed by hand, that text is not here.
    var hiddenTexts: [String] {
        privatePlaces.filter { Redactor.visible([$0.area], under: annotations, unit: unit).isEmpty }.flatMap(\.texts)
    }

    /// Adds blurs over card and phone numbers, emails, amounts and tokens.
    /// These are regular edits: move them, delete them or undo with ⌘Z.
    func addPrivateBlurs() {
        guard !findingPrivate, !saving else { return }
        if isTyping { commitText() }
        errorText = nil
        note = nil
        privateSearch = Task {
            let result = try? await searchForPrivate(base, pixelSize)
            guard !Task.isCancelled else { return false }
            privateSearch = nil
            guard let places = result else {
                errorText = Phrase("Не получилось прочитать весь скрин — ничего не скрыто", "Couldn’t read the whole screenshot — nothing was hidden")
                return false
            }
            privatePlaces = places
            hide(places.map(\.area))
            return true
        }
    }

    private func hide(_ rects: [CGRect]) {
        let fresh = Redactor.visible(rects, under: annotations, unit: unit)
        guard !fresh.isEmpty else {
            note = rects.isEmpty
                ? Phrase("Личного не нашёл — ничего не скрыто", "No private info found — nothing was hidden")
                : Phrase("Всё личное уже скрыто", "All private info is already hidden")
            return
        }
        pushUndo()
        for rect in fresh {
            annotations.append(Annotation(shape: .blur(rect, .cover, 1), ink: .black, width: unit * 4))
        }
        refreshPatches()
        let places = Phrase.count(fresh.count, ru: ("место", "места", "мест"), en: ("place", "places"))
        note = Phrase("Скрыто: \(places.ru). Проверь, всё ли закрыто", "\(places.en) hidden. Check that nothing is left")
    }

    /// Waits for the search that is running now. false: it failed, so what it had to hide is still visible.
    func finishPrivateSearch() async -> Bool {
        await privateSearch?.value ?? true
    }

    /// Runs the work of "Done" once, after the search that is running now. If the search fails, nothing is saved.
    /// It is over when the window is closed or shows what went wrong.
    func finish(_ work: @escaping @MainActor () async -> Void) {
        guard !isFinishing, !saving else { return }
        let search = privateSearch
        finishing = Task {
            if await search?.value ?? true, !Task.isCancelled { await work() }
            if !Task.isCancelled { finishing = nil }
        }
    }

    /// "Cancel" while "Done" still waits: nothing is saved until the user decides.
    func cancelFinishing() {
        finishing?.cancel()
        finishing = nil
    }

    /// The window is closed.
    func stop() {
        cancelFinishing()
        privateSearch?.cancel()
        privateSearch = nil
    }

    // MARK: History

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

    // MARK: Toolbar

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

    /// Tool selection on a non-Latin layout ("и" instead of B).
    /// Latin letters are handled by the toolbar buttons themselves.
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

    /// The slider and Blur/Pixels change the selected blur or the one just drawn.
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

    // MARK: Mouse (coordinates are image pixels)

    /// tolerance is the hit margin in image pixels (≈ 8 screen points).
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
        // Shift: arrows snap to 45°, frames, blurs and crops become squares.
        let shift = NSEvent.modifierFlags.contains(.shift)

        switch tool {
        case .select:
            guard let index = selectedIndex, let snapshot = movingSnapshot else { return }
            let delta = CGVector(dx: point.x - lastPoint.x, dy: point.y - lastPoint.y)
            guard delta.dx != 0 || delta.dy != 0 else { return }
            // Save the "before" snapshot once: one ⌘Z step for the whole drag.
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

    // MARK: Text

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

    // MARK: Crop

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

    /// Applies the crop frame (when leaving the tool).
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

    /// "Crop": apply and return to the previous tool.
    func finishCrop() {
        tool = toolBeforeCrop == .crop ? .select : toolBeforeCrop
    }

    /// Esc while cropping: leave without changes.
    func cancelCrop() {
        cropDraft = crop ?? fullRect
        finishCrop()
    }

    func resetCrop() {
        cropDraft = fullRect
    }

    /// Before saving: finish the text and apply the crop.
    func prepareForSave() {
        if isTyping { commitText() }
        if tool == .crop {
            applyCropDraft()
            cropDraft = crop ?? fullRect
        }
    }

    // MARK: Helpers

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

    // MARK: Blur previews

    /// Computes only the changed areas, one computation at a time:
    /// changes that arrive meanwhile are just remembered,
    /// and then the latest state is computed. The Mac stays cool.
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
        let fingerprint = source.fingerprint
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
            // The picture may have been replaced meanwhile (see adopt).
            if fingerprint == self.source.fingerprint {
                for (id, patch) in output.value {
                    self.patches[id] = patch
                }
            }
            self.rendering = false
            if self.renderAgain {
                self.renderAgain = false
                self.refreshPatches()
            }
        }
    }
}
