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

    /// What VoiceOver says about the card.
    private var spokenTitle: String {
        if processing { return tr("Новый скрин, даю имя", "New screenshot, naming") }
        if item.failed { return tr("Не удалось обработать: \(item.displayName)", "Couldn’t process: \(item.displayName)") }
        return [item.title, item.appTitle, item.category.title].compactMap { $0 }.joined(separator: ", ")
    }

    /// The app and, if turned on, the category. The title is only about the screenshot itself.
    private var details: String? {
        guard !processing else { return nil }
        let parts = [item.appTitle, state.showCategoryBadge ? item.category.title : nil].compactMap { $0 }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private var draftBinding: Binding<String> {
        Binding(get: { shelf.draft }, set: { shelf.draft = $0 })
    }

    var body: some View {
        HStack(spacing: 12) {
            preview
                .overlay {
                    if selectable && !renaming {
                        // Click the image to select, double-click to open, drag to drop elsewhere.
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
                    TextField(tr("Имя файла", "File name"), text: draftBinding)
                        .textFieldStyle(.plain)
                        .font(.system(size: 13, weight: .medium))
                        .focused($fieldFocused)
                        .onSubmit { shelf.commitRename() }
                        .onExitCommand { shelf.cancelRename() }
                        .onChange(of: fieldFocused) { _, focused in
                            if !focused, renaming { shelf.commitRename() }
                        }
                } else if processing {
                    HStack(spacing: 6) {
                        ProgressView().controlSize(.mini)
                        Text(tr("Даю имя…", "Naming…"))
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.glassSecondary)
                    }
                } else {
                    Text(item.failed ? tr("Не удалось обработать", "Couldn’t process") : item.title)
                        .font(.system(size: 13, weight: .medium))
                        .lineLimit(1)
                }

                HStack(spacing: 4) {
                    if item.failed {
                        Text(item.errorLine)
                            .lineLimit(1)
                    } else {
                        if item.isPinned {
                            Image(systemName: "pin.fill")
                                .font(.system(size: 9))
                                .accessibilityLabel(tr("Закреплён наверху", "Pinned to top"))
                        }
                        // On hover, buttons take the place of the time and the name stays whole.
                        if showsActions {
                            if let app = item.appTitle { Text(app).lineLimit(1).padding(.trailing, 92) }
                        } else {
                            RelativeTimeText(
                                date: item.date,
                                prefix: details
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
                    // Click the name to rename (as in Finder), double-click to open, drag to drop elsewhere.
                    FileDragSource(
                        urls: { state.dragURLs(for: item) },
                        onClick: { clicks in
                            if clicks >= 2 {
                                shelf.cancelRename()
                                state.open(item)
                            } else {
                                shelf.beginRename(item)
                            }
                        }
                    )
                    .help("\(item.displayName)\n" + tr("Нажми, чтобы переименовать", "Click to rename"))
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if showsActions { actions }
            }

            if item.failed && hovering {
                iconButton("folder", help: tr("Показать в Finder", "Show in Finder")) { state.reveal(item) }
            }
        }
        .padding(6)
        .frame(height: ShelfView.cardHeight)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(selected ? Color.accentColor.opacity(0.2) : Color.primary.opacity(hovering ? 0.07 : 0))
        )
        .contentShape(Rectangle())
        // The mouse is handled by AppKit layers VoiceOver can't see, so describe the card ourselves.
        .accessibilityElement(children: renaming || item.failed ? .contain : .ignore)
        .accessibilityLabel(spokenTitle)
        .accessibilityValue(selectable ? RelativeTime.string(for: item.date) : "")
        .accessibilityAddTraits(selectable ? .isButton : [])
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityAction { if selectable { state.open(item) } }
        .accessibilityActions {
            if selectable {
                Button(selected ? tr("Снять выделение", "Deselect") : tr("Выделить", "Select")) { shelf.toggleSelection(item.id) }
                Button(tr("Копировать", "Copy")) { copy() }
                Button(tr("Переименовать", "Rename")) { shelf.beginRename(item) }
                if item.isEditable {
                    Button(tr("Редактировать", "Edit")) { state.openEditor(item) }
                }
                Button(tr("В корзину", "Move to Trash")) { state.trash(item) }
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
            await AppState.shared.refreshThumbnail(item)
        }
        .onChange(of: renaming) { _, isRenaming in
            if isRenaming {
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
                Color.clear.overlay(alignment: .topLeading) {
                    Image(nsImage: thumbnail)
                        .resizable()
                        .aspectRatio(contentMode: .fill)
                }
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
            Button(tr("Открыть", "Open")) { state.open(item) }
            Button(tr("Переименовать", "Rename")) { shelf.beginRename(item) }
            Button(tr("Показать в Finder", "Show in Finder")) { state.reveal(item) }
            Button(item.isPinned ? tr("Открепить", "Unpin") : tr("Закрепить наверху", "Pin to Top")) { state.togglePin(item) }
            if item.isVideo {
                Button(tr("Сделать GIF", "Make GIF")) { state.makeGIF(item) }
            }
            if !item.isVideo {
                Button(tr("Поверх всех окон", "Keep on Top")) { FloatingShotController.shared.show(item.currentURL) }
                Button(tr("Пипетка цвета", "Color Picker")) { FloatingShotController.shared.show(item.currentURL, pickColor: true) }
                let count = state.redactTargets(for: item).filter(\.isEditable).count
                if count > 0 {
                    Button(count > 1 ? tr("Скрыть личное: \(count)", "Hide Private Info in \(count)") : tr("Скрыть личное", "Hide Private Info")) {
                        state.redactPrivate(item)
                    }
                }
                Button(tr("Скопировать текст", "Copy Text")) { state.copyText(item) }
                Button(tr("Перевести текст", "Translate Text")) { state.translateText(item) }
                Button(tr("Открыть ссылку или QR-код…", "Open Link or QR Code…")) { state.findLinks(item) }
                Divider()
                if item.isEditable {
                    Button(tr("Редактировать…", "Edit…")) { state.openEditor(item) }
                } else {
                    Text(HistoryItem.gifNote.text)
                }
                if state.hasEditBackup(item) {
                    Button(tr("Вернуть как было до правок", "Revert to Original")) { state.restoreEdit(item) }
                    Button(tr("Удалить оригинал…", "Delete Original…")) { state.deleteOriginals(of: [item]) }
                }
            }
            if item.isRenamed {
                Button(tr("Вернуть исходное имя", "Restore Original Name")) { state.restoreOriginalName(item) }
            }
            Divider()
            Button(tr("В корзину", "Move to Trash"), role: .destructive) { state.trash(item) }
        }
    }

    private var actions: some View {
        HStack(spacing: 0) {
            if item.isEditable {
                iconButton("pencil", help: tr("Редактировать: скрыть, стрелка, рамка", "Edit: hide, arrow, rectangle")) { state.openEditor(item) }
            }
            iconButton("doc.on.doc", help: tr("Копировать", "Copy")) { copy() }
            iconButton("trash", help: tr("В корзину", "Move to Trash")) { state.trash(item) }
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
            .help(tr("Ещё: текст, перевод, закрепить", "More: text, translate, pin"))
            .accessibilityLabel(tr("Ещё", "More"))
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
        shelf.showToast(Phrase("Скопировано", "Copied"), symbol: "doc.on.doc")
    }
}
