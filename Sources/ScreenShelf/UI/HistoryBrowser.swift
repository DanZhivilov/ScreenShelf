import AppKit
import Observation

enum HistoryFilter: CaseIterable, Identifiable {
    case all, pinned, today, week, video

    var id: Self { self }

    var title: String {
        switch self {
        case .all: tr("Все", "All")
        case .pinned: tr("Закреплённые", "Pinned")
        case .today: tr("Сегодня", "Today")
        case .week: tr("Неделя", "This Week")
        case .video: tr("Видео", "Videos")
        }
    }
}

/// The picture of one tile. Each tile has its own, so a loaded one redraws a single image and not the whole grid.
@MainActor
final class LoadedPreview: ObservableObject {
    @Published var image: NSImage?
    @Published var isNear = false
}

/// Which tiles of the History grid exist, by their index. A tile takes about 2 ms to create, so a fast scroll
/// that needs a dozen of them at once stutters. Tiles near the visible ones are created in advance,
/// a few per frame, and distant ones are removed the same way.
@MainActor
@Observable
final class TileWindow {
    /// How many tiles change per frame.
    static let step = 2

    private(set) var built = 0..<0
    /// Tiles that load previews: visible ones and a row around them. The rest would only take memory.
    /// Only the tiles that enter or leave this range are told, so the others don't redraw on every row.
    @ObservationIgnored private(set) var near = 0..<0 {
        didSet {
            for index in Set(oldValue).symmetricDifference(near) { previews.object(forKey: index as NSNumber)?.isNear = near.contains(index) }
        }
    }
    @ObservationIgnored private let previews = NSMapTable<NSNumber, LoadedPreview>.strongToWeakObjects()
    @ObservationIgnored private var wanted = 0..<0
    @ObservationIgnored private var wantedNear = 0..<0
    @ObservationIgnored private var timer: Timer?

    /// What is on screen. Those tiles appear at once, the ones around them later.
    func show(rows: Range<Int>, columns: Int, total: Int) {
        func tiles(_ margin: Int) -> Range<Int> {
            let start = min(total, max(0, rows.lowerBound - margin) * columns)
            return start..<max(start, min(total, (rows.upperBound + margin) * columns))
        }
        let visible = tiles(0)
        wanted = tiles(3)
        wantedNear = tiles(1)
        if !near.overlaps(wantedNear) { near = visible }
        // Fast scrolling can outrun the timer, so there is also a hard limit on what is kept.
        let next = Self.including(visible, in: built.clamped(to: tiles(6)))
        if next != built { built = next }
        guard timer == nil, built != wanted || near != wantedNear else { return }
        // A timer fires at most once per pass of the run loop, so slow frames don't pile up.
        let timer = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { return timer.invalidate() }
                if let next = Self.closer(self.near, to: self.wantedNear) {
                    self.near = next
                } else if let next = Self.closer(self.built, to: self.wanted) {
                    self.built = next
                } else {
                    timer.invalidate()
                    self.timer = nil
                }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
    }

    func reset() {
        timer?.invalidate()
        timer = nil
        built = 0..<0
        near = 0..<0
        previews.removeAllObjects()
        wanted = 0..<0
        wantedNear = 0..<0
    }

    func register(_ preview: LoadedPreview, at index: Int) {
        previews.setObject(preview, forKey: index as NSNumber)
        preview.isNear = near.contains(index)
    }

    /// The visible tiles must exist right now. After a long jump the old ones are of no use.
    static func including(_ visible: Range<Int>, in built: Range<Int>) -> Range<Int> {
        guard visible.lowerBound <= built.upperBound, built.lowerBound <= visible.upperBound else { return visible }
        return min(built.lowerBound, visible.lowerBound)..<max(built.upperBound, visible.upperBound)
    }

    /// A few tiles closer to the goal. nil when there is nothing left to do.
    /// One end grows while the other shrinks, so a long scroll doesn't pile up old tiles.
    static func closer(_ built: Range<Int>, to wanted: Range<Int>) -> Range<Int>? {
        guard built != wanted else { return nil }
        guard built.overlaps(wanted) else { return wanted.lowerBound..<min(wanted.lowerBound + step, wanted.upperBound) }
        var low = built.lowerBound, high = built.upperBound
        if high < wanted.upperBound {
            high = min(high + step, wanted.upperBound)
        } else if low > wanted.lowerBound {
            low = max(low - step, wanted.lowerBound)
        }
        if low < wanted.lowerBound { low = min(low + step, wanted.lowerBound) }
        if high > wanted.upperBound { high = max(high - step, wanted.upperBound) }
        return low..<high
    }
}

/// State of the History window: search, filter, selection and renaming.
@MainActor
@Observable
final class HistoryBrowser {
    static let shared = HistoryBrowser()

    var query = "" { didSet { if query != oldValue { keepVisibleSelection() } } }
    var filter: HistoryFilter = .all { didSet { if filter != oldValue { keepVisibleSelection() } } }

    private(set) var selection: Set<UUID> = []
    /// The tile the keyboard is on. The grid scrolls to it.
    private(set) var focusID: UUID?
    /// Where a Shift selection starts.
    @ObservationIgnored private var anchorID: UUID?
    /// Tiles in a row, for the up and down arrows.
    @ObservationIgnored var columns = 1

    @ObservationIgnored let tiles = TileWindow()

    var renamingID: UUID?
    var draft = ""

    private var state: AppState { .shared }

    /// Window closed: release previews and start from scratch next time.
    func reset() {
        tiles.reset()
        renamingID = nil
        deselect()
        query = ""
        filter = .all
    }

    // MARK: What is shown

    var items: [HistoryItem] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let calendar = Calendar.current
        let weekAgo = Date().addingTimeInterval(-7 * 24 * 60 * 60)
        let found = state.history.filter { item in
            switch filter {
            case .all: break
            case .pinned: if !item.isPinned { return false }
            case .today: if !calendar.isDateInToday(item.date) { return false }
            case .week: if item.date < weekAgo { return false }
            case .video: if !item.isVideo { return false }
            }
            return text.isEmpty || state.matches(item, query: text)
        }
        return found.filter(\.isPinned) + found.filter { !$0.isPinned }
    }

    var selectedItems: [HistoryItem] {
        selection.isEmpty ? [] : items.filter { selection.contains($0.id) }
    }

    /// What a command from a tile applies to: the whole selection if the tile is part of it.
    func targets(for item: HistoryItem) -> [HistoryItem] {
        selection.contains(item.id) ? selectedItems : [item]
    }

    // MARK: Selection, as in Finder

    func click(_ id: UUID, modifiers: NSEvent.ModifierFlags = []) {
        renamingID = nil
        if modifiers.contains(.command) {
            if selection.remove(id) == nil { selection.insert(id) }
            anchorID = id
        } else if modifiers.contains(.shift), let anchorID {
            selectRange(from: anchorID, to: id)
        } else {
            selection = [id]
            anchorID = id
        }
        focusID = id
    }

    func selectAll() {
        selection = Set(items.filter { !$0.failed }.map(\.id))
    }

    func deselect() {
        selection = []
        anchorID = nil
        focusID = nil
    }

    private func selectRange(from start: UUID, to end: UUID) {
        let ids = items.map(\.id)
        guard let a = ids.firstIndex(of: start), let b = ids.firstIndex(of: end) else {
            selection = [end]
            return
        }
        selection = Set(ids[min(a, b)...max(a, b)])
    }

    private func move(by step: Int, extend: Bool) {
        let ids = items.map(\.id)
        guard !ids.isEmpty else { return }
        guard let current = focusID.flatMap(ids.firstIndex(of:)) else {
            click(ids[0])
            return
        }
        let next = current + step
        guard ids.indices.contains(next) else { return }
        click(ids[next], modifiers: extend ? .shift : [])
    }

    /// Nothing invisible stays selected, or a command would touch screenshots the user doesn't see.
    private func keepVisibleSelection() {
        guard !selection.isEmpty else { return }
        selection.formIntersection(items.map(\.id))
        if let focusID, !selection.contains(focusID) { self.focusID = nil }
    }

    // MARK: Commands

    func beginRename(_ item: HistoryItem) {
        guard !item.failed else { return }
        selection = [item.id]
        focusID = item.id
        anchorID = item.id
        draft = item.baseName
        renamingID = item.id
    }

    func commitRename(_ item: HistoryItem) {
        guard renamingID == item.id else { return }
        renamingID = nil
        state.rename(item, to: draft)
    }

    func trash(_ items: [HistoryItem]) {
        let shown = self.items.map(\.id)
        let ids = Set(items.map(\.id))
        // The keyboard moves on to the next tile.
        let next = shown.firstIndex(where: ids.contains).flatMap { start in
            shown[start...].first { !ids.contains($0) } ?? shown[..<start].last
        }
        state.trash(items)
        deselect()
        if let next, state.history.contains(where: { $0.id == next }) { click(next) }
    }

    func copy(_ items: [HistoryItem]) {
        guard let first = items.first else { return }
        if items.count == 1 { state.copy(first) } else { state.copyFiles(items) }
    }

    /// true means the key is handled. Typing in the search and rename fields is left alone.
    /// Letters are matched by position, so they work on a Russian layout too.
    func handleKey(_ event: NSEvent) -> Bool {
        if event.window?.firstResponder is NSText { return false }
        let modifiers = event.modifierFlags.intersection([.command, .shift, .option, .control])
        let selected = selectedItems
        switch (event.keyCode, modifiers) {
        case (123, []), (123, .shift): move(by: -1, extend: modifiers == .shift)
        case (124, []), (124, .shift): move(by: 1, extend: modifiers == .shift)
        case (125, []), (125, .shift): move(by: columns, extend: modifiers == .shift)
        case (126, []), (126, .shift): move(by: -columns, extend: modifiers == .shift)
        case (0, .command): selectAll() // A
        case (53, []) where !selection.isEmpty: deselect() // Esc
        case (6, .command): state.undoTrash() // Z
        case (36, []) where !selected.isEmpty, (76, []) where !selected.isEmpty: selected.forEach(state.open) // Return
        case (49, []) where !selected.isEmpty: // Space
            FloatingShotController.shared.show(selected.filter { !$0.isVideo }.map(\.currentURL))
        case (8, .command) where !selected.isEmpty: copy(selected) // C
        case (15, .command) where selected.count == 1: beginRename(selected[0]) // R
        case (51, []) where !selected.isEmpty, (117, []) where !selected.isEmpty, (51, .command) where !selected.isEmpty:
            trash(selected)
        default: return false
        }
        return true
    }
}
