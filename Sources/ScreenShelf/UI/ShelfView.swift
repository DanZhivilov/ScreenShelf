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

    static let cardHeight: CGFloat = 56
    static let cardSpacing: CGFloat = 4
    static let visibleCards = 5

    static func listHeight(forCards count: Int) -> Double {
        let n = Double(max(count, 0))
        return n * Double(cardHeight) + max(0, n - 1) * Double(cardSpacing)
    }

    /// Высота списка: сколько нужно карточкам, но не больше выбранной пользователем.
    private var contentHeight: CGFloat { CGFloat(Self.listHeight(forCards: items.count)) }
    private var listHeight: CGFloat { min(contentHeight, CGFloat(state.shelfListHeight)) }

    var body: some View {
        Group {
            VStack(alignment: .leading, spacing: 6) {
                header

                if items.isEmpty {
                    Text(state.shelf.searching && !state.shelf.query.isEmpty ? "Ничего не нашлось" : "Скринов пока нет")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 56)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical) {
                            VStack(spacing: Self.cardSpacing) {
                                ForEach(items) { item in
                                    ShelfCard(item: item)
                                        .id(item.id)
                                        .transition(
                                            reduceMotion
                                                ? .opacity
                                                : .move(edge: .top).combined(with: .opacity)
                                        )
                                }
                            }
                        }
                        .scrollIndicators(contentHeight > listHeight + 1 ? .automatic : .never)
                        .frame(height: listHeight)
                        // Стрелки на клавиатуре — список едет за выбранным скрином.
                        .onChange(of: state.shelf.keyboardFocusID) { _, id in
                            guard let id else { return }
                            withAnimation(.easeInOut(duration: 0.15)) {
                                proxy.scrollTo(id)
                            }
                        }
                    }
                }

                if let toast = state.shelf.toast {
                    ToastRow(toast: toast) { state.shelf.runToastAction() }
                        .transition(.opacity)
                }

                footer
            }
            .padding(10)
            .frame(width: CGFloat(state.shelfWidth))
            .background { ShelfGlass(tint: state.shelfTintColor, transparency: state.shelfTransparency) }
            .overlay(alignment: .topLeading) {
                ResizeHandle()
            }
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(duration: 0.35), value: items.map(\.id))
        .animation(.easeInOut(duration: 0.2), value: state.shelf.toast?.id)
        .onHover { state.shelf.hovering = $0 }
        .overlay {
            if state.shelf.dropTargeted {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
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

    @ViewBuilder
    private var footer: some View {
        let selected = state.selectedItems
        HStack(spacing: 12) {
            if selected.isEmpty {
                Button {
                    state.openRoot()
                } label: {
                    Label("Открыть папку", systemImage: "folder")
                }
                Spacer()
                if state.readyShelfItems.count > 1 {
                    Button("Выбрать все") { state.selectAll() }
                }
            } else {
                Text("Выбрано: \(selected.count)")
                    .foregroundStyle(.primary)
                Spacer()
                if !selected.filter({ !$0.isVideo }).isEmpty {
                    Menu {
                        Button("Шпаргалка поверх окон") {
                            let images = selected.filter { !$0.isVideo }.sorted { $0.date < $1.date }
                            FloatingShotController.shared.show(images.map(\.currentURL))
                        }
                        Button("Собрать в PDF") { state.exportPDF(selected) }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                    .menuStyle(.borderlessButton)
                    .menuIndicator(.hidden)
                    .fixedSize()
                    .help("Шпаргалка поверх окон или PDF")
                    .accessibilityLabel("Ещё: шпаргалка или PDF")
                }
                Button {
                    state.share(selected)
                } label: {
                    Label("Отправить", systemImage: "square.and.arrow.up")
                }
                Button {
                    state.copyFiles(selected)
                } label: {
                    Label("Копировать", systemImage: "doc.on.doc")
                }
                Button {
                    state.shelf.selection = []
                } label: {
                    Image(systemName: "xmark.circle")
                }
                .help("Снять выделение")
                .accessibilityLabel("Снять выделение")
            }
        }
        .buttonStyle(.plain)
        .font(.system(size: 12))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 6)
        .padding(.bottom, 2)
    }

    private var header: some View {
        HStack(spacing: 10) {
            if state.shelf.searching {
                TextField("Имя, приложение или текст", text: queryBinding)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .focused($searchFocused)
                    .onExitCommand { state.shelf.endSearch() }
                    .padding(.leading, 18) // место под ручку изменения размера
            } else {
                Text("ScreenShelf")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 18) // место под ручку изменения размера
                Spacer()
            }
            Button {
                if state.shelf.searching {
                    state.shelf.endSearch()
                } else {
                    state.shelf.beginSearch()
                }
            } label: {
                Image(systemName: state.shelf.searching ? "xmark.circle.fill" : "magnifyingglass")
            }
            .help(state.shelf.searching ? "Закрыть поиск" : "Поиск по имени и тексту на скринах")
            .accessibilityLabel(state.shelf.searching ? "Закрыть поиск" : "Поиск")
            Button {
                state.showHistory()
            } label: {
                Image(systemName: "square.grid.2x2")
            }
            .help("Все скрины — История")
            .accessibilityLabel("История скринов")
            Button {
                state.shelf.pinned.toggle()
            } label: {
                Image(systemName: state.shelf.pinned ? "pin.fill" : "pin")
            }
            .help(state.shelf.pinned ? "Открепить" : "Закрепить")
            .accessibilityLabel(state.shelf.pinned ? "Открепить полочку" : "Закрепить полочку")
            Button {
                state.shelf.hide()
            } label: {
                Image(systemName: "xmark")
            }
            .help("Скрыть")
            .accessibilityLabel("Скрыть полочку")
        }
        .buttonStyle(.plain)
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 6)
        .padding(.top, 2)
    }
}


/// Стекло полочки поверх размытия окна: плотность, цвет и блик по краю.
private struct ShelfGlass: View {
    let tint: Color?
    /// 1 — чистое стекло, 0 — непрозрачно.
    let transparency: Double

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 22, style: .continuous)
        ZStack {
            Color(nsColor: .windowBackgroundColor).opacity(1 - transparency)
            if let tint {
                tint.opacity(0.22 + 0.18 * transparency)
            }
            // Мягкий свет сверху, как у стекла.
            LinearGradient(
                colors: [Color.white.opacity(0.10), Color.white.opacity(0)],
                startPoint: .top,
                endPoint: .center
            )
        }
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: [Color.white.opacity(0.55), Color.white.opacity(0.08), Color.white.opacity(0.25)],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                lineWidth: 1
            )
        )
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
                .foregroundStyle(.secondary)
            Text(toast.text)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(2)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)
            if let title = toast.actionTitle {
                Button(title, action: action)
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color.accentColor)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.07))
        )
    }
}
