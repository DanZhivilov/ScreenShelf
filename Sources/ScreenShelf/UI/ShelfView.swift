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

    /// Высота всей полочки. Размер задаёт окно, а содержимое его заполняет —
    /// поэтому при анимации они не могут разъехаться.
    static func height(list: CGFloat) -> CGFloat {
        padding * 2 + headerHeight + footerHeight + sectionSpacing * 2 + list
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Self.sectionSpacing) {
            header
                .frame(height: Self.headerHeight)

            list
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            // Плашка занимает место нижней строки, а не раздвигает полочку.
            ZStack {
                if let toast = state.shelf.toast {
                    ToastRow(toast: toast) { state.shelf.runToastAction() }
                        .transition(.opacity)
                } else {
                    footer
                        .transition(.opacity)
                }
            }
            .frame(height: Self.footerHeight)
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
        // Брось картинку или видео на полочку — она останется под рукой.
        .onDrop(of: [.fileURL], isTargeted: Binding(
            get: { state.shelf.dropTargeted },
            set: { state.shelf.dropTargeted = $0 }
        )) { providers in
            for provider in providers {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url else { return }
                    Task { @MainActor in
                        AppState.shared.addDropped([url])
                    }
                }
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
            // Стрелки на клавиатуре — список едет за выбранным скрином.
            .onChange(of: state.shelf.keyboardFocusID) { _, id in
                guard let id else { return }
                withAnimation(.easeInOut(duration: 0.15)) {
                    proxy.scrollTo(id)
                }
            }
        }
        .overlay {
            if items.isEmpty {
                Text(state.shelf.searching && !state.shelf.query.isEmpty ? "Ничего не нашлось" : "Скринов пока нет")
                    .font(.system(size: 12))
                    .foregroundStyle(.glassSecondary)
                    .transition(.opacity)
            }
        }
        .animation(.easeInOut(duration: 0.2), value: items.isEmpty)
    }

    /// Новый скрин съезжает сверху; удалённый тает на месте, а соседи смыкаются.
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
                        Label("Открыть папку", systemImage: "folder")
                    }
                    Spacer()
                    if state.readyShelfItems.count > 1 {
                        Button("Выбрать все") { state.selectAll() }
                    }
                }
            } else {
                // На узкой полочке подписи не помещаются — остаются одни значки.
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
            Text("Выбрано: \(selected.count)")
                .foregroundStyle(Color.primary)
                .fixedSize()
            Spacer(minLength: 8)
            if selected.contains(where: { !$0.isVideo }) {
                Menu {
                    Button("Шпаргалка поверх окон") {
                        let images = selected.filter { !$0.isVideo }.sorted { $0.date < $1.date }
                        FloatingShotController.shared.show(images.map(\.currentURL))
                    }
                    Button("Собрать в PDF") { state.exportPDF(selected) }
                } label: {
                    Image(systemName: "ellipsis.circle")
                        .frame(width: 24, height: 22)
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .help("Шпаргалка поверх окон или PDF")
                .accessibilityLabel("Ещё: шпаргалка или PDF")
            }
            if titles {
                Button { state.share(selected) } label: {
                    Label("Отправить", systemImage: "square.and.arrow.up").fixedSize()
                }
                Button { copySelected(selected) } label: {
                    Label("Копировать", systemImage: "doc.on.doc").fixedSize()
                }
            } else {
                IconButton(title: "Отправить", symbol: "square.and.arrow.up") { state.share(selected) }
                IconButton(title: "Копировать", symbol: "doc.on.doc") { copySelected(selected) }
            }
            IconButton(title: "Снять выделение", symbol: "xmark.circle") { state.shelf.selection = [] }
        }
    }

    private func copySelected(_ selected: [HistoryItem]) {
        state.copyFiles(selected)
        state.shelf.showToast("Скопировано: \(selected.count)", symbol: "doc.on.doc")
    }

    private var header: some View {
        HStack(spacing: 2) {
            if state.shelf.searching {
                TextField("Поиск", text: queryBinding)
                    .textFieldStyle(.plain)
                    .foregroundStyle(Color.primary)
                    .font(.system(size: 14))
                    .focused($searchFocused)
                    .onExitCommand { state.shelf.endSearch() }
            } else {
                Text("Скрины")
                    .foregroundStyle(Color.primary)
                    .font(.system(size: 15, weight: .semibold))
                Spacer()
            }
            IconButton(
                title: state.shelf.searching ? "Закрыть поиск" : "Поиск",
                symbol: state.shelf.searching ? "xmark.circle.fill" : "magnifyingglass",
                help: state.shelf.searching ? "Закрыть поиск" : "Поиск по имени и тексту на скринах — ⌘F"
            ) {
                if state.shelf.searching {
                    state.shelf.endSearch()
                } else {
                    state.shelf.beginSearch()
                }
            }
            IconButton(title: "История скринов", symbol: "square.grid.2x2", help: "Все скрины — История") {
                state.showHistory()
            }
            IconButton(
                title: state.shelf.pinned ? "Открепить полочку" : "Закрепить полочку",
                symbol: state.shelf.pinned ? "pin.fill" : "pin"
            ) {
                state.shelf.pinned.toggle()
            }
            IconButton(title: "Скрыть полочку", symbol: "xmark") { state.shelf.hide() }
        }
        .buttonStyle(.plain)
        .font(.system(size: 13))
        .foregroundStyle(.glassSecondary)
        .padding(.leading, 8)
        .padding(.top, 4)
    }
}


/// Плотность для тех, кому стекло слишком прозрачное. На 100% слоя нет — чистое системное стекло.
private struct ShelfDensity: View {
    /// 1 — чистое стекло, 0 — непрозрачно.
    let transparency: Double

    var body: some View {
        Color(nsColor: .windowBackgroundColor)
            .opacity(1 - transparency)
            .clipShape(.rect(cornerRadius: ShelfView.cornerRadius))
            .animation(.easeInOut(duration: 0.25), value: transparency)
    }
}


/// Плашка над нижней строкой: что произошло и, если можно, кнопка («Вернуть»).
private struct ToastRow: View {
    let toast: ShelfToast
    let action: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: toast.symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.glassSecondary)
            Text(toast.text)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(toast.text)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let title = toast.actionTitle {
                Button(title, action: action)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .padding(.horizontal, 10)
        .frame(maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.07))
        )
    }
}
