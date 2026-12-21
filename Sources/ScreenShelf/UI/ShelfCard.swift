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
    private var showsActions: Bool { hovering && !renaming && selectable }

    /// Что VoiceOver скажет о карточке.
    private var spokenTitle: String {
        if processing { return "Новый скрин, даю имя" }
        if item.failed { return "Не удалось обработать: \(item.displayName)" }
        return "\(item.title), \(item.category.rawValue)"
    }

    private var draftBinding: Binding<String> {
        Binding(get: { shelf.draft }, set: { shelf.draft = $0 })
    }

    var body: some View {
        HStack(spacing: 12) {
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
                        .font(.system(size: 13, weight: .medium))
                        .focused($fieldFocused)
                        .onSubmit(commitRename)
                        .onExitCommand { shelf.renamingID = nil }
                } else if processing {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text("Даю имя…")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.glassSecondary)
                    }
                } else {
                    Text(item.failed ? "Не удалось обработать" : item.title)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                }

                HStack(spacing: 4) {
                    if item.failed {
                        Text(item.errorText ?? "Ошибка")
                            .lineLimit(1)
                    } else {
                        if item.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9))
                                .accessibilityLabel("Закреплён наверху")
                        }
                        // При наведении место времени занимают кнопки, а имя остаётся целым.
                        if showsActions {
                            if state.showCategoryBadge { Text(item.category.rawValue) }
                        } else {
                            RelativeTimeText(
                                date: item.date,
                                prefix: !processing && state.showCategoryBadge ? item.category.rawValue : nil
                            )
                        }
                    }
                }
                .font(.system(size: 11))
                .foregroundStyle(.glassSecondary)
                .frame(height: 16)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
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
                    .help("\(item.displayName)\nНажми, чтобы переименовать")
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if showsActions { actions }
            }

            if item.failed && hovering {
                iconButton("folder", help: "Показать в Finder") { state.reveal(item) }
            }
        }
        .padding(6)
        .frame(height: ShelfView.cardHeight)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.2) : Color.primary.opacity(hovering ? 0.07 : 0))
        )
        .contentShape(Rectangle())
        // Мышь ловят слои AppKit, которых VoiceOver не видит, — описываем карточку сами.
        .accessibilityElement(children: renaming || item.failed ? .contain : .ignore)
        .accessibilityLabel(spokenTitle)
        .accessibilityValue(selectable ? RelativeTime.string(for: item.date) : "")
        .accessibilityAddTraits(selectable ? .isButton : [])
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction { if selectable { state.open(item) } }
        .accessibilityActions {
            if selectable {
                Button(selected ? "Снять выделение" : "Выделить") { shelf.toggleSelection(item.id) }
                Button("Копировать") { copy() }
                Button("Переименовать") { shelf.renamingID = item.id }
                if !item.isVideo {
                    Button("Редактировать") { state.openEditor(item) }
                }
                Button("В корзину") { state.trash(item) }
            }
        }
        .onHover { inside in
            if inside {
                shelf.hoveringID = item.id
            } else if shelf.hoveringID == item.id {
                shelf.hoveringID = nil
            }
        }
        .contextMenu { menuItems }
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
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.06))
            if let thumbnail = shelf.thumbnails[item.id] {
                Image(nsImage: thumbnail)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .transition(.opacity)
            } else if item.failed {
                Image(systemName: "exclamationmark.triangle")
                    .foregroundStyle(.glassSecondary)
            }
            if item.isVideo {
                VStack {
                    Spacer()
                    HStack(spacing: 2) {
                        if let duration = item.duration {
                            Text(Duration.seconds(duration), format: .time(pattern: .minuteSecond))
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
        .animation(.easeOut(duration: 0.15), value: shelf.thumbnails[item.id] == nil)
        .frame(width: 76, height: 50)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.1), lineWidth: 0.5)
        }
        .overlay(alignment: .topLeading) {
            if selected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 14))
                    .foregroundStyle(.white, Color.accentColor)
                    .padding(2)
            }
        }
    }

    @ViewBuilder
    private var menuItems: some View {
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

    private var actions: some View {
        HStack(spacing: 0) {
            if !item.isVideo {
                iconButton("pencil", help: "Редактировать: скрыть, стрелка, рамка") { state.openEditor(item) }
            }
            iconButton("doc.on.doc", help: "Копировать") { copy() }
            iconButton("trash", help: "В корзину") { state.trash(item) }
            Menu {
                menuItems
            } label: {
                Image(systemName: "ellipsis")
                    .font(.system(size: 12, weight: .medium))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .menuStyle(.button)
            .buttonStyle(.plain)
            .menuIndicator(.hidden)
            .fixedSize()
            .foregroundStyle(.glassSecondary)
            .help("Ещё: текст, перевод, закрепить")
            .accessibilityLabel("Ещё")
        }
    }

    private func iconButton(_ symbol: String, help: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(.glassSecondary)
                .frame(width: 22, height: 22)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel(help)
    }

    private func copy() {
        state.copy(item)
        shelf.showToast("Скопировано", symbol: "doc.on.doc")
    }

    private func commitRename() {
        state.rename(item, to: shelf.draft)
        shelf.renamingID = nil
    }
}
