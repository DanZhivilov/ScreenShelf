import AppKit
import SwiftUI

/// All screenshots in a grid: search by name, app and text, filters, dragging and actions.
struct HistoryView: View {
    @Environment(AppState.self) private var state
    @FocusState private var searchFocused: Bool

    @Bindable private var browser = HistoryBrowser.shared

    private static let spacing: CGFloat = 20
    private static let tileWidth: CGFloat = 190

    var body: some View {
        let visible = browser.items
        Group {
            if visible.isEmpty {
                empty.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                grid(visible)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minWidth: 760, minHeight: 420)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !browser.selection.isEmpty { SelectionBar(items: browser.selectedItems) }
        }
        .background {
            // ⌘F goes straight to search.
            Button("") { searchFocused = true }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .navigationTitle(tr("История", "History"))
        .navigationSubtitle(Phrase.screenshots(visible.count).text)
        .searchable(text: $browser.query, placement: .toolbar, prompt: tr("Имя или текст", "Name or text"))
        .searchFocused($searchFocused)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker(tr("Фильтр", "Filter"), selection: $browser.filter) {
                    ForEach(HistoryFilter.allCases) { filter in
                        Text(filter.title).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            ToolbarItem(placement: .primaryAction) {
                Button(tr("Открыть папку скринов", "Open Screenshots Folder"), systemImage: "folder") { state.openRoot() }
                    .help(tr("Открыть папку скринов", "Open Screenshots Folder"))
            }
        }
    }

    private struct Shown: Equatable {
        var rows: Range<Int>
        var columns: Int
        var total: Int
    }

    private func grid(_ visible: [HistoryItem]) -> some View {
        GeometryReader { geometry in
            let width = geometry.size.width - Self.spacing * 2
            let columns = max(1, Int((width + Self.spacing) / (Self.tileWidth + Self.spacing)))
            ScrollViewReader { proxy in
                ScrollView {
                    HistoryRows(items: visible, columns: columns, spacing: Self.spacing, tiles: browser.tiles)
                        .padding(Self.spacing)
                        .background {
                            // A click past the tiles clears the selection.
                            Color.clear.contentShape(Rectangle()).onTapGesture {
                                browser.renamingID = nil
                                browser.deselect()
                            }
                        }
                }
                .onScrollGeometryChange(for: Shown.self) { scroll in
                    let top = scroll.visibleRect.minY - Self.spacing
                    let first = max(0, Int(top / HistoryRows.pitch))
                    let last = Int(((top + scroll.visibleRect.height) / HistoryRows.pitch).rounded(.up))
                    return Shown(rows: first..<max(first + 1, last), columns: columns, total: visible.count)
                } action: { _, shown in
                    browser.tiles.show(rows: shown.rows, columns: shown.columns, total: shown.total)
                }
                .onChange(of: browser.focusID) { _, id in
                    guard let id, let index = browser.items.firstIndex(where: { $0.id == id }) else { return }
                    let row = index / columns
                    if !browser.tiles.built.contains(index) {
                        // The keyboard moves on from a tile that was scrolled far away.
                        browser.tiles.show(rows: row..<row + 1, columns: columns, total: visible.count)
                    }
                    DispatchQueue.main.async { proxy.scrollTo(id) }
                }
            }
            .onChange(of: columns, initial: true) { _, columns in browser.columns = columns }
        }
    }

    @ViewBuilder
    private var empty: some View {
        if !browser.query.isEmpty {
            ContentUnavailableView {
                Label(tr("Ничего не нашлось", "No Results"), systemImage: "magnifyingglass")
            } description: {
                Text(tr("Попробуй другое слово.", "Try another word."))
            } actions: {
                if browser.filter != .all { showAll }
            }
        } else if browser.filter != .all, !state.history.isEmpty {
            ContentUnavailableView {
                Label(tr("Здесь пусто", "Nothing Here"), systemImage: "line.3.horizontal.decrease.circle")
            } description: {
                Text(tr("В «\(browser.filter.title)» нет скринов.", "No screenshots in “\(browser.filter.title)”."))
            } actions: {
                showAll
            }
        } else if let problem = state.folderProblem {
            ContentUnavailableView {
                Label(problem.title.text, systemImage: "folder.badge.questionmark")
            } description: {
                Text(problem.explanation.text)
            } actions: {
                Button(tr("Исправить…", "Fix…")) { state.showFolderHelp() }
            }
        } else {
            ContentUnavailableView(
                tr("Скринов пока нет", "No Screenshots Yet"),
                systemImage: "photo.on.rectangle",
                description: Text(tr("Нажми ⌘⇧4, и скрин появится здесь.", "Press ⌘⇧4 to take one, and it’ll show up here."))
            )
        }
    }

    private var showAll: some View {
        Button(tr("Показать все", "Show All")) { browser.filter = .all }
    }
}

/// Commands for the selected screenshots.
private struct SelectionBar: View {
    let items: [HistoryItem]

    @Environment(AppState.self) private var state
    private var browser: HistoryBrowser { .shared }

    var body: some View {
        HStack(spacing: 18) {
            Text(tr("Выбрано: \(items.count)", "\(items.count) selected"))
                .foregroundStyle(.secondary)
                .monospacedDigit()
            if items.count == 1 {
                button(tr("Переименовать", "Rename"), "pencil", key: "⌘R") { browser.beginRename(items[0]) }
            }
            button(tr("Копировать", "Copy"), "doc.on.doc", key: "⌘C") { browser.copy(items) }
            button(tr("Отправить", "Share"), "square.and.arrow.up") {
                state.share(items, from: WindowManager.shared.window(id: "history")?.contentView)
            }
            button(tr("В корзину", "Move to Trash"), "trash", key: "⌫") { browser.trash(items) }
            IconButton(title: tr("Снять выделение", "Deselect"), symbol: "xmark", help: tr("Снять выделение — Esc", "Deselect — Esc")) {
                browser.deselect()
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 13))
        .lineLimit(1)
        .fixedSize()
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .frame(height: 40)
        .glassEffect(.regular, in: .capsule)
        .padding(.bottom, 16)
    }

    private func button(_ title: String, _ symbol: String, key: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).contentShape(Rectangle())
        }
        .help(key.map { "\(title) — \($0)" } ?? title)
    }
}

/// Rows of tiles. Only the tiles from the window around the visible area exist, see TileWindow.
private struct HistoryRows: View {
    let items: [HistoryItem]
    let columns: Int
    let spacing: CGFloat
    let tiles: TileWindow

    static let pitch: CGFloat = 206

    /// A place in a row. It is empty if the tile isn't created yet, or at the end of the last row.
    private struct Cell: Identifiable {
        let index: Int
        let item: HistoryItem?
        /// Follows the screenshot: a new one shifts the tiles instead of creating them again.
        var id: String { item?.id.uuidString ?? "\(index)" }
    }

    private func cells(in row: Int, built: Range<Int>) -> [Cell] {
        (row * columns..<(row + 1) * columns).map { Cell(index: $0, item: built.contains($0) ? items[$0] : nil) }
    }

    var body: some View {
        let count = (items.count + columns - 1) / columns
        let built = tiles.built.clamped(to: 0..<items.count)
        let rows = built.isEmpty ? 0..<0 : built.lowerBound / columns..<(built.upperBound - 1) / columns + 1
        VStack(spacing: 0) {
            Color.clear.frame(height: CGFloat(rows.lowerBound) * Self.pitch)
            ForEach(rows, id: \.self) { row in
                HStack(alignment: .top, spacing: spacing) {
                    ForEach(cells(in: row, built: built)) { cell in
                        if let item = cell.item {
                            HistoryTile(item: item, index: cell.index)
                                .id(item.id)
                                .frame(maxWidth: .infinity)
                        } else {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                        }
                    }
                }
                .frame(height: Self.pitch, alignment: .top)
            }
            Color.clear.frame(height: CGFloat(count - rows.upperBound) * Self.pitch)
        }
    }
}

private struct HistoryTile: View {
    let item: HistoryItem
    let index: Int

    @Environment(AppState.self) private var state
    @FocusState private var fieldFocused: Bool

    private var browser: HistoryBrowser { .shared }
    private var selected: Bool { browser.selection.contains(item.id) }
    private var renaming: Bool { browser.renamingID == item.id }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            preview
                .padding(4)
                .background {
                    if selected {
                        RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.accentColor.opacity(0.9))
                    }
                }
                .overlay {
                    // Click selects, double-click opens, dragging drops into any app.
                    FileDragSource(
                        urls: { browser.targets(for: item).filter { !$0.failed }.map(\.currentURL) },
                        onClick: { clicks in
                            if clicks >= 2, !item.failed {
                                state.open(item)
                            } else {
                                browser.click(item.id, modifiers: NSEvent.modifierFlags)
                            }
                        }
                    )
                }
                .padding(.bottom, 2)

            VStack(alignment: .leading, spacing: 3) {
                name
                HStack(spacing: 4) {
                    if item.isPinned {
                        Image(systemName: "pin.fill").font(.system(size: 9))
                    }
                    if item.failed {
                        Text(item.errorLine).lineLimit(1)
                    } else {
                        RelativeTimeText(date: item.date, prefix: item.appTitle)
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 6)
        }
        .accessibilityElement(children: renaming ? .contain : .ignore)
        .accessibilityLabel(item.failed ? tr("Не удалось обработать: \(item.displayName)", "Couldn’t process: \(item.displayName)") : item.title)
        .accessibilityValue([item.appTitle, RelativeTime.string(for: item.date)].compactMap { $0 }.joined(separator: ", "))
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { if !item.failed { state.open(item) } }
        .accessibilityActions {
            Button(selected ? tr("Снять выделение", "Deselect") : tr("Выделить", "Select")) { browser.click(item.id, modifiers: .command) }
            if !item.failed {
                Button(tr("Переименовать", "Rename")) { browser.beginRename(item) }
                Button(tr("Копировать", "Copy")) { state.copy(item) }
            }
            Button(tr("В корзину", "Move to Trash")) { browser.trash([item]) }
        }
        .contextMenu { menu(browser.targets(for: item)) }
        .onChange(of: renaming) { _, isRenaming in
            if isRenaming { fieldFocused = true }
        }
    }

    @ViewBuilder
    private var name: some View {
        if renaming {
            TextField(tr("Имя файла", "File name"), text: Binding(get: { browser.draft }, set: { browser.draft = $0 }))
                .textFieldStyle(.roundedBorder)
                .font(.system(size: 13))
                .focused($fieldFocused)
                .onSubmit { browser.commitRename(item) }
                .onExitCommand { browser.renamingID = nil }
        } else {
            Text(item.failed ? item.displayName : item.title)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .contentShape(Rectangle())
                .onTapGesture {
                    // As on the shelf: a click on the name renames.
                    let modifiers = NSEvent.modifierFlags.intersection([.command, .shift])
                    if modifiers.isEmpty, !item.failed { browser.beginRename(item) } else { browser.click(item.id, modifiers: modifiers) }
                }
                .help(item.failed ? item.displayName : "\(item.displayName)\n" + tr("Нажми, чтобы переименовать", "Click to rename"))
        }
    }

    @ViewBuilder
    private func menu(_ items: [HistoryItem]) -> some View {
        let ready = items.filter { !$0.failed }
        let images = ready.filter { !$0.isVideo }
        if ready.count == 1, let item = ready.first {
            Button(tr("Открыть", "Open")) { state.open(item) }
            Button(tr("Переименовать", "Rename")) { browser.beginRename(item) }
            Button(tr("Показать в Finder", "Show in Finder")) { state.reveal(item) }
        }
        if !ready.isEmpty {
            let pinned = ready.allSatisfy(\.isPinned)
            Button(pinned ? tr("Открепить", "Unpin") : tr("Закрепить наверху", "Pin to Top")) { state.setPinned(!pinned, for: ready) }
            Button(tr("Копировать", "Copy")) { browser.copy(ready) }
        }
        if ready.count == 1, let item = ready.first, item.isVideo {
            Button(tr("Сделать GIF", "Make GIF")) { state.makeGIF(item) }
        }
        if !images.isEmpty {
            Button(tr("Поверх всех окон", "Keep on Top")) { FloatingShotController.shared.show(images.map(\.currentURL)) }
        }
        if images.count > 1 {
            Button(tr("Собрать в PDF", "Make PDF")) { state.exportPDF(images) }
        }
        if ready.count == 1, let item = images.first {
            Divider()
            if item.isEditable {
                Button(tr("Редактировать…", "Edit…")) { state.openEditor(item) }
                Button(tr("Скрыть личное", "Hide Private Info")) { state.redactPrivate([item]) }
            } else {
                Text(HistoryItem.gifNote.text)
            }
            if state.hasEditBackup(item) {
                Button(tr("Вернуть как было до правок", "Revert to Original")) { state.restoreEdit(item) }
                Button(tr("Удалить оригинал…", "Delete Original…")) { state.deleteOriginals(of: [item]) }
            }
            Divider()
            Button(tr("Скопировать текст", "Copy Text")) { state.copyText(item) }
            Button(tr("Перевести текст", "Translate Text")) { state.translateText(item) }
            Button(tr("Открыть ссылку или QR-код…", "Open Link or QR Code…")) { state.findLinks(item) }
        }
        let renamed = ready.filter(\.isRenamed)
        if !renamed.isEmpty {
            Divider()
            Button(renamed.count == 1 ? tr("Вернуть исходное имя", "Restore Original Name") : tr("Вернуть исходные имена", "Restore Original Names")) {
                renamed.forEach(state.restoreOriginalName)
            }
        }
        Divider()
        Button(items.count == 1 ? tr("В корзину", "Move to Trash") : tr("В корзину: \(items.count)", "Move \(items.count) to Trash"), role: .destructive) {
            browser.trash(items)
        }
    }

    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(nsColor: .windowBackgroundColor))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.primary.opacity(0.06)))
            TilePreview(item: item, index: index)
            if item.isVideo {
                Image(systemName: "play.fill")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(5)
                    .background(Color.black.opacity(0.55), in: Circle())
                    .padding(6)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
        }
        .frame(height: 136)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
        )
    }
}

/// Changes together with the picture in the file, so a preview knows when to load it again.
struct PictureKey: Equatable {
    let url: URL
    let version: Int

    @MainActor
    init(_ item: HistoryItem) {
        url = item.currentURL
        version = AppState.shared.pictureVersions[item.id] ?? 0
    }
}

/// The picture in a tile, loaded while the tile is near the visible area.
private struct TilePreview: View {
    let item: HistoryItem
    let index: Int
    @StateObject private var loaded = LoadedPreview()

    var body: some View {
        ZStack {
            if let image = loaded.image {
                Color.clear.overlay(alignment: .topLeading) {
                    Image(nsImage: image)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
            } else {
                Image(systemName: item.failed ? "exclamationmark.triangle" : (item.isVideo ? "film" : "photo"))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onChange(of: index, initial: true) { _, index in HistoryBrowser.shared.tiles.register(loaded, at: index) }
        .task(id: loaded.isNear ? PictureKey(item) : nil) {
            // Only the previews near the visible area stay in memory, however long the history is.
            guard loaded.isNear else { return loaded.image = nil }
            guard let image = await PreviewLoader.lanes[index % PreviewLoader.lanes.count].load(item), !Task.isCancelled else { return }
            loaded.image = image
        }
    }
}

/// Full-size screenshots take a lot of memory while they are being read, so only two are read at a time.
private actor PreviewLoader {
    static let lanes = [PreviewLoader(), PreviewLoader()]

    func load(_ item: HistoryItem) async -> NSImage? {
        // The tile may be gone by the time its turn comes.
        guard !Task.isCancelled else { return nil }
        guard !item.isVideo else { return await Thumbnailer.thumbnail(for: item, box: Thumbnailer.historyBox) }
        guard let image = Thumbnailer.cover(url: item.currentURL, box: Thumbnailer.historyBox) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}
