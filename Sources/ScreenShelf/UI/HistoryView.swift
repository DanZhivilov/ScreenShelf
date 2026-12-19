import AppKit
import Observation
import SwiftUI

enum HistoryFilter: String, CaseIterable, Identifiable {
    case all = "Все"
    case pinned = "Закреплённые"
    case today = "Сегодня"
    case week = "Неделя"
    case video = "Видео"

    var id: String { rawValue }
}

/// Состояние окна «История». Превью живут только пока окно открыто.
@MainActor
@Observable
final class HistoryBrowser {
    static let shared = HistoryBrowser()

    var query = ""
    var filter: HistoryFilter = .all
    var thumbnails: [UUID: NSImage] = [:]

    /// Окно закрыли — отпускаем превью и сбрасываем поиск.
    func reset() {
        thumbnails = [:]
        query = ""
        filter = .all
    }
}

/// Все скрины сеткой: поиск по имени, приложению и тексту, фильтры, перетаскивание и действия.
struct HistoryView: View {
    @Environment(AppState.self) private var state
    @FocusState private var searchFocused: Bool

    private var browser: HistoryBrowser { HistoryBrowser.shared }

    private var items: [HistoryItem] {
        let query = browser.query.trimmingCharacters(in: .whitespacesAndNewlines)
        let calendar = Calendar.current
        let weekAgo = Date().addingTimeInterval(-7 * 24 * 60 * 60)
        let ordered = state.history.filter(\.isPinned) + state.history.filter { !$0.isPinned }
        return ordered.filter { item in
            switch browser.filter {
            case .all: break
            case .pinned: if !item.isPinned { return false }
            case .today: if !calendar.isDateInToday(item.date) { return false }
            case .week: if item.date < weekAgo { return false }
            case .video: if !item.isVideo { return false }
            }
            return query.isEmpty || state.matches(item, query: query)
        }
    }

    var body: some View {
        let visible = items
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Имя, приложение или текст на скрине", text: Binding(
                        get: { HistoryBrowser.shared.query },
                        set: { HistoryBrowser.shared.query = $0 }
                    ))
                    .textFieldStyle(.plain)
                    .focused($searchFocused)
                    .onExitCommand { HistoryBrowser.shared.query = "" }
                    if !browser.query.isEmpty {
                        Button {
                            HistoryBrowser.shared.query = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Очистить поиск")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 8, style: .continuous))

                Picker("", selection: Binding(
                    get: { HistoryBrowser.shared.filter },
                    set: { HistoryBrowser.shared.filter = $0 }
                )) {
                    ForEach(HistoryFilter.allCases) { filter in
                        Text(filter.rawValue).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
            }
            .padding(.horizontal, 16)
            .padding(.top, 34) // под прозрачной строкой заголовка
            .padding(.bottom, 12)

            Divider()

            if visible.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: browser.query.isEmpty ? "photo.on.rectangle" : "magnifyingglass")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text(browser.query.isEmpty ? "Здесь пока пусто" : "Ничего не нашлось")
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 180, maximum: 260), spacing: 14)],
                        spacing: 16
                    ) {
                        ForEach(visible) { item in
                            HistoryTile(item: item)
                        }
                    }
                    .padding(16)
                }
            }

            Divider()

            HStack {
                Text("Показано \(visible.count) из \(state.history.count)")
                Spacer()
                Button("Открыть папку скринов") { state.openRoot() }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentColor)
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
        .frame(minWidth: 640, minHeight: 420)
        .background {
            // ⌘F — сразу к поиску.
            Button("") { searchFocused = true }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .allowsHitTesting(false)
        }
        .onAppear { searchFocused = true }
    }
}

private struct HistoryTile: View {
    let item: HistoryItem

    @Environment(AppState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            preview
                .overlay {
                    if !item.failed {
                        // Двойной клик — открыть, тянуть — перетащить в любое приложение.
                        FileDragSource(
                            urls: { [item.currentURL] },
                            onClick: { clicks in
                                if clicks >= 2 { state.open(item) }
                            }
                        )
                    }
                }

            Text(item.displayName)
                .font(.system(size: 11, weight: .medium))
                .lineLimit(1)
                .truncationMode(.middle)
                .help(item.displayName)
            HStack(spacing: 4) {
                if item.isPinned {
                    Image(systemName: "pin.fill").foregroundStyle(.orange)
                }
                Text([item.app, RelativeTime.string(for: item.date)].compactMap { $0 }.joined(separator: " · "))
                    .lineLimit(1)
            }
            .font(.system(size: 10))
            .foregroundStyle(.secondary)
        }
        .contextMenu {
            if !item.failed {
                Button("Открыть") { state.open(item) }
                Button("Показать в Finder") { state.reveal(item) }
                Button(item.isPinned ? "Открепить" : "Закрепить наверху") { state.togglePin(item) }
                Button("Копировать") { state.copy(item) }
                if item.isVideo {
                    Button("Сделать GIF") { state.makeGIF(item) }
                }
                if !item.isVideo {
                    Button("Поверх всех окон") { FloatingShotController.shared.show(item.currentURL) }
                    Button("Скрыть личное") { state.redactPrivate(item) }
                    Button("Скопировать текст") { state.copyText(item) }
                    Button("Перевести текст") { state.translateText(item) }
                    Button("Открыть ссылку или QR-код…") { state.findLinks(item) }
                    Button("Редактировать…") { state.openEditor(item) }
                }
                Divider()
            }
            Button("В корзину", role: .destructive) { state.trash(item) }
        }
        .task(id: item.currentURL) {
            if let image = await Self.loadThumbnail(item) {
                HistoryBrowser.shared.thumbnails[item.id] = image
            }
        }
    }

    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.06))
            if let thumbnail = HistoryBrowser.shared.thumbnails[item.id] {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
            } else {
                Image(systemName: item.failed ? "exclamationmark.triangle" : (item.isVideo ? "film" : "photo"))
                    .foregroundStyle(.secondary)
            }
            if item.isVideo {
                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        Image(systemName: "play.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(.white)
                            .padding(5)
                            .background(Color.black.opacity(0.55), in: Circle())
                            .padding(6)
                    }
                }
            }
        }
        .frame(height: 120)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    /// Превью чётче, чем на полочке (плитка крупнее), но всё равно уменьшенное — без полной картинки в памяти.
    private static func loadThumbnail(_ item: HistoryItem) async -> NSImage? {
        if item.isVideo {
            return await Thumbnailer.thumbnail(for: item)
        }
        let url = item.currentURL
        let image = await Task.detached(priority: .utility) {
            Unchecked(value: Thumbnailer.cgImage(url: url, maxPixelSize: 520))
        }.value.value
        guard let image else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: image.width, height: image.height))
    }
}
