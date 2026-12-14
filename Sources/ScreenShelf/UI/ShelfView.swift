import SwiftUI

struct ShelfView: View {
    @Environment(AppState.self) private var state
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var items: [HistoryItem] { state.shelfItems }

    static let cardHeight: CGFloat = 56
    static let cardSpacing: CGFloat = 4
    static let visibleCards = 5

    /// Видно до 5 карточек, остальное — прокруткой.
    private var listHeight: CGFloat {
        let n = CGFloat(min(items.count, Self.visibleCards))
        return n * Self.cardHeight + max(0, n - 1) * Self.cardSpacing
    }

    var body: some View {
        GlassEffectContainer {
            VStack(alignment: .leading, spacing: 6) {
                header

                if items.isEmpty {
                    Text("Скринов пока нет")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, minHeight: 56)
                } else {
                    ScrollView(.vertical) {
                        VStack(spacing: Self.cardSpacing) {
                            ForEach(items) { item in
                                ShelfCard(item: item)
                                    .transition(
                                        reduceMotion
                                            ? .opacity
                                            : .move(edge: .top).combined(with: .opacity)
                                    )
                            }
                        }
                    }
                    .scrollIndicators(items.count > Self.visibleCards ? .automatic : .never)
                    .frame(height: listHeight)
                }

                footer
            }
            .padding(10)
            .frame(width: 300)
            .glassCard(cornerRadius: 22)
        }
        .animation(reduceMotion ? .easeInOut(duration: 0.15) : .spring(duration: 0.35), value: items.map(\.id))
        .onHover { state.shelf.hovering = $0 }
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
            Text("ScreenShelf")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                state.shelf.pinned.toggle()
            } label: {
                Image(systemName: state.shelf.pinned ? "pin.fill" : "pin")
            }
            .help(state.shelf.pinned ? "Открепить" : "Закрепить")
            Button {
                state.shelf.hide()
            } label: {
                Image(systemName: "xmark")
            }
            .help("Скрыть")
        }
        .buttonStyle(.plain)
        .font(.system(size: 12, weight: .medium))
        .padding(.horizontal, 6)
        .padding(.top, 2)
    }
}
