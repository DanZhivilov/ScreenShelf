import AppKit
import SwiftUI

struct ShelfView: View {
    @Environment(AppState.self) private var state
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @FocusState private var searchFocused: Bool

    private var items: [HistoryItem] { state.visibleShelfItems }

    private var queryBinding: Binding<String> {
        Binding(get: { state.shelf.query }, set: { state.shelf.query = $0 })
    }

    static let cornerRadius: CGFloat = 26
    static let cardHeight: CGFloat = 62
    static let cardSpacing: CGFloat = 2
    static let visibleCards = 5

    static func listHeight(forCards count: Int) -> Double {
        let n = Double(max(count, 0))
        return n * Double(cardHeight) + max(0, n - 1) * Double(cardSpacing)
    }

    static let padding: CGFloat = 10
    static let sectionSpacing: CGFloat = 6
    static let headerHeight: CGFloat = 28
    static let footerHeight: CGFloat = 30
    /// The second line of a toast.
    static let noteHeight: CGFloat = 18

    /// Height of the whole shelf. The window sets the size and the content fills it,
    /// so they can't drift apart during animation.
    static func height(list: CGFloat) -> CGFloat {
        padding * 2 + headerHeight + footerHeight + sectionSpacing * 2 + list
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Self.sectionSpacing) {
            header
                .frame(height: Self.headerHeight)

            list
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
                // After the frame: an empty list has no size of its own, and the text would be cut off.
                .overlay {
                    if items.isEmpty {
                        empty
                            .font(.system(size: 12))
                            .foregroundStyle(.glassSecondary)
                            .transition(.opacity)
                    }
                }
                .animation(.easeInOut(duration: 0.2), value: items.isEmpty)

            // The toast takes the place of the bottom row instead of expanding the shelf.
            ZStack {
                if let toast = state.shelf.toast {
                    ToastRow(toast: toast, action: state.shelf.runToastAction, noteAction: state.shelf.runToastNote)
                        .transition(.opacity)
                } else {
                    footer
                        .transition(.opacity)
                }
            }
            .frame(height: Self.footerHeight + (state.shelf.toast?.note == nil ? 0 : Self.noteHeight))
            .animation(.easeInOut(duration: 0.2), value: state.shelf.toast == nil)
        }
        .padding(Self.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ShelfDensity(transparency: state.shelfTransparency) }
        .overlay(alignment: .topLeading) {
            ResizeHandle()
        }
        .onHover { state.shelf.hovering = $0 }
        .overlay {
            if state.shelf.dropTargeted {
                RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .allowsHitTesting(false)
            }
        }
        // Drop an image or video on the shelf to keep it at hand.
        .onDrop(of: [.fileURL], isTargeted: Binding(
            get: { state.shelf.dropTargeted },
            set: { state.shelf.dropTargeted = $0 }
        )) { providers in
            // All together, so that one message tells about all of them. Loading has to start right here.
            let loading = providers.map { provider in
                let (stream, result) = AsyncStream.makeStream(of: URL.self)
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    if let url { result.yield(url) }
                    result.finish()
                }
                return stream
            }
            Task { @MainActor in
                var urls: [URL] = []
                for file in loading { for await url in file { urls.append(url) } }
                if !urls.isEmpty { AppState.shared.addDropped(urls) }
            }
            return !providers.isEmpty
        }
        .onChange(of: state.shelf.searching) { _, isSearching in
            if isSearching {
                state.shelf.makeKey()
                searchFocused = true
            }
            state.shelf.relayoutSoon()
        }
        .onChange(of: state.shelf.query) { _, _ in
            state.shelf.relayoutSoon()
        }
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView(.vertical) {
                VStack(spacing: Self.cardSpacing) {
                    ForEach(items) { item in
                        ShelfCard(item: item)
                            .id(item.id)
                            .transition(cardTransition)
                    }
                }
                .animation(reduceMotion ? .easeInOut(duration: 0.15) : .smooth(duration: 0.32), value: items.map(\.id))
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollIndicators(.automatic)
            // Arrow keys: the list follows the selected screenshot.
            .onChange(of: state.shelf.keyboardFocusID) { _, id in
                guard let id else { return }
                withAnimation(.easeInOut(duration: 0.15)) {
                    proxy.scrollTo(id)
                }
            }
        }
    }

    /// Says what to do next, not only that there is nothing here.
    @ViewBuilder
    private var empty: some View {
        if state.shelf.searching, !state.shelf.query.isEmpty {
            Text(tr("Ничего не нашлось", "No results"))
        } else if let problem = state.folderProblem {
            VStack(spacing: 6) {
                Text(problem.title.text).lineLimit(1).truncationMode(.middle)
                Button(tr("Исправить…", "Fix…")) { state.showFolderHelp() }
                    .controlSize(.small)
            }
        } else {
            VStack(spacing: 3) {
                Text(tr("Скринов пока нет", "No screenshots yet")).fontWeight(.medium).foregroundStyle(Color.primary)
                Text(tr("Нажми ⌘⇧4, чтобы сделать первый", "Press ⌘⇧4 to take one"))
            }
        }
    }

    /// A new screenshot slides in from the top; a deleted one fades in place and its neighbors close up.
    private var cardTransition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        return .asymmetric(
            insertion: .move(edge: .top).combined(with: .opacity),
            removal: .opacity.combined(with: .scale(scale: 0.94))
        )
    }

    @ViewBuilder
    private var footer: some View {
        let selected = state.selectedItems
        Group {
            if selected.isEmpty {
                HStack(spacing: 12) {
                    Button {
                        state.openRoot()
                    } label: {
                        Label(tr("Открыть папку", "Open Folder"), systemImage: "folder")
                    }
                    Spacer()
                    if state.readyShelfItems.count > 1 {
                        Button(tr("Выбрать все", "Select All")) { state.selectAll() }
                    }
                }
            } else {
                // Labels don't fit on a narrow shelf, so only icons remain.
                ViewThatFits(in: .horizontal) {
                    selectionBar(selected, titles: true)
                    selectionBar(selected, titles: false)
                }
            }
        }
        .lineLimit(1)
        .buttonStyle(.plain)
        .font(.system(size: 12))
        .foregroundStyle(.glassSecondary)
        .frame(minHeight: 22)
        .padding(.horizontal, 6)
        .padding(.bottom, 2)
    }

    private func selectionBar(_ selected: [HistoryItem], titles: Bool) -> some View {
        HStack(spacing: titles ? 12 : 4) {
            Text(tr("Выбрано: \(selected.count)", "\(selected.count) selected"))
                .foregroundStyle(Color.primary)
                .fixedSize()
            Spacer(minLength: 8)
            if selected.contains(where: { !$0.isVideo }) {
                Menu {
                    Button(tr("Шпаргалка поверх окон", "Keep on Top")) {
                        let images = selected.filter { !$0.isVideo }.sorted { $0.date < $1.date }
                        FloatingShotController.shared.show(images.map(\.currentURL))
                    }
                    Button(tr("Собрать в PDF", "Make PDF")) { state.exportPDF(selected) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(width: 24, height: 22)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help(tr("Шпаргалка поверх окон или PDF", "Keep on top or make a PDF"))
                .accessibilityLabel(tr("Ещё: шпаргалка или PDF", "More: keep on top or make a PDF"))
            }
            if titles {
                Button { state.share(selected) } label: {
                    Label(tr("Отправить", "Share"), systemImage: "square.and.arrow.up").fixedSize()
                }
                Button { copySelected(selected) } label: {
                    Label(tr("Копировать", "Copy"), systemImage: "doc.on.doc").fixedSize()
                }
            } else {
                IconButton(title: tr("Отправить", "Share"), symbol: "square.and.arrow.up") { state.share(selected) }
                IconButton(title: tr("Копировать", "Copy"), symbol: "doc.on.doc") { copySelected(selected) }
            }
            IconButton(title: tr("Снять выделение", "Deselect all"), symbol: "xmark.circle") { state.shelf.selection = [] }
        }
    }

    private func copySelected(_ selected: [HistoryItem]) {
        state.copyFiles(selected)
        state.shelf.showToast(Phrase("Скопировано: \(selected.count)", "\(selected.count) copied"), symbol: "doc.on.doc")
    }

    private var header: some View {
        HStack(spacing: 2) {
            if state.shelf.searching {
                TextField(tr("Поиск", "Search"), text: queryBinding)
                    .textFieldStyle(.plain)
                    .foregroundStyle(Color.primary)
                    .font(.system(size: 14))
                    .focused($searchFocused)
                    .onExitCommand { state.shelf.endSearch() }
            } else {
                Text(tr("Скрины", "Screenshots"))
                    .foregroundStyle(Color.primary)
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
            }
            IconButton(
                title: state.shelf.searching ? tr("Закрыть поиск", "Close search") : tr("Поиск", "Search"),
                symbol: state.shelf.searching ? "xmark.circle.fill" : "magnifyingglass",
                help: state.shelf.searching ? tr("Закрыть поиск", "Close search") : tr("Поиск по имени и тексту на скринах — ⌘F", "Search names and text in screenshots — ⌘F")
            ) {
                if state.shelf.searching {
                    state.shelf.endSearch()
                } else {
                    state.shelf.beginSearch()
                }
            }
            IconButton(title: tr("История скринов", "Screenshot history"), symbol: "square.grid.2x2", help: tr("Все скрины — История", "All screenshots — History")) {
                state.showHistory()
            }
            IconButton(
                title: state.shelf.pinned ? tr("Открепить полочку", "Unpin the shelf") : tr("Закрепить полочку", "Pin the shelf"),
                symbol: state.shelf.pinned ? "pin.fill" : "pin"
            ) {
                state.shelf.pinned.toggle()
            }
            IconButton(title: tr("Скрыть полочку", "Hide the shelf"), symbol: "xmark") { state.shelf.hide() }
        }
        .buttonStyle(.plain)
        .font(.system(size: 13))
        .foregroundStyle(.glassSecondary)
        .padding(.leading, 8)
        .padding(.top, 4)
    }
}


/// Extra density for those who find the glass too transparent. At 100% there is no layer, just system glass.
private struct ShelfDensity: View {
    /// 1 is clear glass, 0 is opaque.
    let transparency: Double

    var body: some View {
        Color(nsColor: .windowBackgroundColor)
            .opacity(1 - transparency)
            .clipShape(.rect(cornerRadius: ShelfView.cornerRadius))
            .animation(.easeInOut(duration: 0.25), value: transparency)
    }
}


/// Toast above the bottom row: what happened and, if possible, a button (Undo).
struct ToastRow: View {
    let toast: ShelfToast
    let action: () -> Void
    let noteAction: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: toast.symbol)
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.glassSecondary)
                    .frame(width: 16)
                Text(toast.text.text)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(toast.details?.text ?? toast.text.text)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if let title = toast.actionTitle { button(title, action) }
            }
            if let note = toast.note {
                HStack(spacing: 8) {
                    Text(note.text.text)
                        .font(.system(size: 11))
                        .foregroundStyle(.glassSecondary)
                        .lineLimit(1)
                        .help(note.text.text)
                        .padding(.leading, 24)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    button(note.buttonTitle, noteAction)
                }
            }
        }
        .padding(.horizontal, 10)
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.07))
        )
    }

    private func button(_ title: Phrase, _ action: @escaping () -> Void) -> some View {
        Button(title.text, action: action)
            .buttonStyle(.plain)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Color.accentColor)
            .fixedSize()
    }
}
