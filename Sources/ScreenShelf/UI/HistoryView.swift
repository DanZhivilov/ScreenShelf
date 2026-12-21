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

    @Bindable private var browser = HistoryBrowser.shared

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
        Group {
            if visible.isEmpty {
                Group {
                    if browser.query.isEmpty {
                        ContentUnavailableView(
                            "Здесь пока пусто",
                            systemImage: "photo.on.rectangle",
                            description: Text("Сделай скрин — ⌘⇧4, и он появится тут.")
                        )
                    } else {
                        ContentUnavailableView(
                            "Ничего не нашлось",
                            systemImage: "magnifyingglass",
                            description: Text("Попробуй другое слово или фильтр «Все».")
                        )
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(
                        columns: [GridItem(.adaptive(minimum: 190, maximum: 280), spacing: 20)],
                        spacing: 24
                    ) {
                        ForEach(visible) { item in
                            HistoryTile(item: item)
                        }
                    }
                    .padding(20)
                }
            }

        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .frame(minWidth: 760, minHeight: 420)
        .background {
            // ⌘F — сразу к поиску.
            Button("") { searchFocused = true }
                .keyboardShortcut("f", modifiers: .command)
                .opacity(0)
                .allowsHitTesting(false)
        }
        .navigationTitle("История")
        .navigationSubtitle("\(visible.count) \(AppState.plural(visible.count, "скрин", "скрина", "скринов"))")
        .searchable(text: $browser.query, placement: .toolbar, prompt: "Имя или текст")
        .searchFocused($searchFocused)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Picker("Фильтр", selection: $browser.filter) {
                    ForEach(HistoryFilter.allCases) { filter in
                        Text(filter.rawValue).tag(filter)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            ToolbarItem(placement: .primaryAction) {
                Button("Открыть папку скринов", systemImage: "folder") { state.openRoot() }
                    .help("Открыть папку скринов")
            }
        }
    }
}

private struct HistoryTile: View {
    let item: HistoryItem

    @Environment(AppState.self) private var state

    /// Приложение — только если его ещё нет в названии.
    private var appName: String? {
        guard let app = item.app, !item.title.localizedStandardContains(app) else { return nil }
        return app.capitalized
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            preview
                .padding(.bottom, 5)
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

            Text(item.title)
                .font(.system(size: 13, weight: .medium))
                .lineLimit(1)
                .help(item.displayName)
            HStack(spacing: 4) {
                if item.isPinned {
                    Image(systemName: "pin.fill").font(.system(size: 9))
                }
                RelativeTimeText(date: item.date, prefix: appName)
            }
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.failed ? "Не удалось обработать: \(item.displayName)" : item.title)
        .accessibilityValue(RelativeTime.string(for: item.date))
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { if !item.failed { state.open(item) } }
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
            RoundedRectangle(cornerRadius: 14, style: .continuous)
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
        .frame(height: 136)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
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
