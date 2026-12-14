import AppKit
import SwiftUI

struct ShelfView: View {
    @Environment(AppState.self) private var state
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var items: [HistoryItem] { state.shelfItems }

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
                    .scrollIndicators(contentHeight > listHeight + 1 ? .automatic : .never)
                    .frame(height: listHeight)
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
                .padding(.leading, 18) // место под ручку изменения размера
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
