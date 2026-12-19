import AppKit
import SwiftUI

struct ShelfCard: View {
    let item: HistoryItem

    @Environment(AppState.self) private var state
    @FocusState private var fieldFocused: Bool

    private var shelf: ShelfController { state.shelf }
    private var renaming: Bool { shelf.renamingID == item.id }
    private var hovering: Bool { shelf.hoveringID == item.id }
    private var processing: Bool { state.isPending(item) }
    private var selected: Bool { shelf.selection.contains(item.id) }
    private var selectable: Bool { !processing && !item.failed }

    private var draftBinding: Binding<String> {
        Binding(get: { shelf.draft }, set: { shelf.draft = $0 })
    }

    var body: some View {
        HStack(spacing: 10) {
            preview
                .overlay {
                    if selectable && !renaming {
                        // Клик по картинке — выделить, двойной — открыть, тянуть — перетащить.
                        FileDragSource(
                            urls: { state.dragURLs(for: item) },
                            onClick: { clicks in
                                if clicks >= 2 {
                                    state.open(item)
                                } else {
                                    shelf.toggleSelection(item.id)
                                }
                            }
                        )
                    }
                }

            VStack(alignment: .leading, spacing: 3) {
                if renaming {
                    TextField("Имя файла", text: draftBinding)
                        .textFieldStyle(.plain)
                        .font(.system(size: 12, weight: .medium))
                        .focused($fieldFocused)
                        .onSubmit(commitRename)
                        .onExitCommand { shelf.renamingID = nil }
                } else if processing {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("Даю имя…")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                } else {
                    Text(item.failed ? "Не удалось обработать" : item.displayName)
                        .font(.system(size: 12, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .help(selectable ? "Нажми, чтобы переименовать" : "")
                }

                HStack(spacing: 6) {
                    if item.failed {
                        Text(item.errorText ?? "Ошибка")
                            .font(.system(size: 10))
                            .foregroundStyle(.red)
                            .lineLimit(1)
                    } else if !processing && state.showCategoryBadge {
                        CategoryBadge(category: item.category)
                    }
                    if item.isPinned {
                        Image(systemName: "pin.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(.orange)
                            .help("Закреплён наверху")
                    }
                    Text(RelativeTime.string(for: item.date))
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay {
                if selectable && !renaming {
                    // Клик по имени — переименовать (как в Finder), двойной — открыть, тянуть — перетащить.
                    FileDragSource(
                        urls: { state.dragURLs(for: item) },
                        onClick: { clicks in
                            if clicks >= 2 {
                                shelf.renamingID = nil
                                state.open(item)
                            } else {
                                shelf.renamingID = item.id
                            }
                        }
                    )
                }
            }

            if hovering && !renaming && selectable {
                actions
            } else if item.failed && hovering {
                iconButton("folder", help: "Показать в Finder", tint: .secondary) { state.reveal(item) }
            }
        }
        .padding(6)
        .frame(height: ShelfView.cardHeight)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(hovering ? 0.08 : 0))
        )
        .contentShape(Rectangle())
        .onHover { inside in
            if inside {
                shelf.hoveringID = item.id
            } else if shelf.hoveringID == item.id {
                shelf.hoveringID = nil
            }
        }
        .contextMenu {
            if selectable {
                Button("Открыть") { state.open(item) }
                Button("Переименовать") { shelf.renamingID = item.id }
                Button("Показать в Finder") { state.reveal(item) }
                Button(item.isPinned ? "Открепить" : "Закрепить наверху") { state.togglePin(item) }
                if item.isVideo {
                    Button("Сделать GIF") { state.makeGIF(item) }
                }
                if !item.isVideo {
                    Button("Поверх всех окон") { FloatingShotController.shared.show(item.currentURL) }
                    Button("Пипетка цвета") { FloatingShotController.shared.show(item.currentURL, pickColor: true) }
                    Button("Скрыть личное") { state.redactPrivate(item) }
                    Button("Скопировать текст") { state.copyText(item) }
                    Button("Перевести текст") { state.translateText(item) }
                    Button("Открыть ссылку или QR-код…") { state.findLinks(item) }
                    Divider()
                    Button("Редактировать…") { state.openEditor(item) }
                    if state.hasEditBackup(item) {
                        Button("Вернуть как было до правок") { state.restoreEdit(item) }
                    }
                }
                Button("Вернуть исходное имя") { state.restoreOriginalName(item) }
                Divider()
                Button("В корзину", role: .destructive) { state.trash(item) }
            }
        }
        .task(id: item.currentURL) {
            if let image = await Thumbnailer.thumbnail(for: item) {
                shelf.thumbnails[item.id] = image
            }
        }
        .onChange(of: renaming) { _, isRenaming in
            if isRenaming {
                shelf.draft = item.baseName
                shelf.makeKey()
                fieldFocused = true
            }
        }
    }

    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.primary.opacity(0.06))
            if let thumbnail = shelf.thumbnails[item.id] {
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
                    HStack(spacing: 2) {
                        Image(systemName: "play.fill")
                        if let duration = item.duration {
                            Text(Namer.formatDuration(duration))
                        }
                    }
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 1)
                    .background(Color.black.opacity(0.55), in: Capsule())
                    .padding(3)
                }
            }
        }
        .frame(width: 64, height: 44)
        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        .overlay(alignment: .topLeading) {
            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.white, Color.accentColor)
                    .padding(2)
            }
        }
    }

    private var actions: some View {
        HStack(spacing: 2) {
            if !item.isVideo {
                iconButton("pencil", help: "Редактировать: скрыть, стрелка, рамка", tint: .secondary) {
                    state.openEditor(item)
                }
            }
            if !item.isVideo {
                iconButton("text.viewfinder", help: "Скопировать текст со скрина", tint: .secondary) {
                    state.copyText(item)
                }
            }
            iconButton("doc.on.doc", help: "Копировать", tint: .secondary) { state.copy(item) }
            iconButton("trash", help: "В корзину", tint: .red) { state.trash(item) }
        }
    }

    private func iconButton(_ symbol: String, help: String, tint: Color,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(tint)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private func commitRename() {
        state.rename(item, to: shelf.draft)
        shelf.renamingID = nil
    }
}
