import AppKit
import SwiftUI

enum SettingsTab: CaseIterable {
    case shelf, general, folder, updates, feedback

    var title: Phrase {
        switch self {
        case .shelf: Phrase("Полочка", "Shelf")
        case .general: Phrase("Основное", "General")
        case .folder: Phrase("Скрины", "Screenshots")
        case .updates: Phrase("Обновления", "Updates")
        case .feedback: Phrase("Обратная связь", "Feedback")
        }
    }

    var symbol: String {
        switch self {
        case .shelf: "rectangle.stack"
        case .general: "gearshape"
        case .folder: "folder"
        case .updates: "arrow.down.circle"
        case .feedback: "bubble.left.and.text.bubble.right"
        }
    }
}

struct SettingsView: View {
    let tab: SettingsTab
    @Environment(AppState.self) private var state

    /// Undo and Redo change the text in the field, but the field doesn't report it, so the counter would lie.
    private func readUndoneText(_ change: Notification) {
        guard let manager = change.object as? UndoManager else { return }
        for case let editor as NSTextView in NSApplication.shared.windows.compactMap(\.firstResponder) where editor.undoManager === manager {
            editor.didChangeText()
        }
    }

    var body: some View {
        @Bindable var state = state

        Form {
            switch tab {
            case .shelf:
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(tr("Цвет", "Color"))
                        HStack(spacing: 12) {
                            ForEach(ShelfTint.presets) { tint in
                                TintSwatch(tint: tint, selected: state.shelfTint == tint) {
                                    state.shelfTint = tint
                                }
                            }
                            Divider().frame(height: 22)
                            CustomColorButton(
                                color: state.customTint,
                                selected: state.shelfTint == .custom
                            ) {
                                ColorPanelBridge.shared.open(initial: state.customTint) { color in
                                    state.customTint = color
                                }
                            }
                        }
                    }
                    .padding(.vertical, 4)

                    VStack(alignment: .leading) {
                        HStack {
                            Text(tr("Прозрачность", "Transparency"))
                            Spacer()
                            Text("\(Int((state.shelfTransparency * 100).rounded()))%")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $state.shelfTransparency, in: 0...1) {
                            Text(tr("Прозрачность", "Transparency"))
                        } minimumValueLabel: {
                            Image(systemName: "square.fill").foregroundStyle(.secondary)
                        } maximumValueLabel: {
                            Image(systemName: "square.dashed").foregroundStyle(.secondary)
                        }
                        .labelsHidden()
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text(tr("Прятать через", "Hide after"))
                            Spacer()
                            Text(tr("\(Int(state.autoHideSeconds)) с", "\(Int(state.autoHideSeconds)) sec"))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: Binding(
                                get: { state.autoHideSeconds },
                                set: { state.autoHideSeconds = $0.rounded() }
                            ), in: 1...60) { Text(tr("Прятать через", "Hide after")) }
                            .labelsHidden()
                            .accessibilityValue(Phrase.count(
                                Int(state.autoHideSeconds),
                                ru: ("секунда", "секунды", "секунд"), en: ("second", "seconds")
                            ).text)
                    }

                    Toggle(tr("Точка на значке, когда есть новые скрины", "Show a dot on the menu bar icon for new screenshots"), isOn: $state.showNewDot)
                    Toggle(tr("Показывать категорию на карточках", "Show categories on cards"), isOn: $state.showCategoryBadge)

                    Button(tr("Стандартный размер полочки", "Reset Shelf Size")) { state.resetShelfSize() }
                } footer: {
                    Text(tr("Пока открыты настройки, полочка видна и не прячется — сразу видно, что меняется.", "The shelf stays visible while Settings is open, so you can see your changes right away."))
                }
            case .general:
                Section {
                    // Label in both languages, so anyone can find the switch.
                    Picker("Язык / Language", selection: $state.language) {
                        ForEach(AppLanguage.allCases) { language in
                            Text(language.title).tag(language)
                        }
                    }
                    .pickerStyle(.segmented)
                }

                Section(tr("Запуск", "Startup")) {
                    Toggle(tr("Открывать при входе", "Open at login"), isOn: Binding(
                        get: { state.launchAtLogin },
                        set: { state.setLaunchAtLogin($0) }
                    ))
                    if let error = state.loginError { problemText(error) }
                }

                Section(tr("После скрина", "After a screenshot")) {
                    Toggle(tr("Показывать полочку", "Show the shelf"), isOn: Binding(
                        get: { !state.pausePopup },
                        set: { state.pausePopup = !$0 }
                    ))
                    Toggle(tr("Не показывать поверх полноэкранных программ", "Stay hidden over full-screen apps"), isOn: $state.quietInFullScreen)
                        .disabled(state.pausePopup)
                    Toggle(tr("Копировать скрин в буфер", "Copy the screenshot to the clipboard"), isOn: $state.autoCopyNew)
                }

                Section(tr("Клавиши и мышь", "Keyboard and pointer")) {
                    Picker(tr("Открыть полочку", "Open the shelf"), selection: $state.hotKeyPreset) {
                        ForEach(HotKeyPreset.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }
                    if let error = state.hotKeyError { problemText(error) }
                    Toggle(tr("⌥⇧C копирует последний скрин", "⌥⇧C copies the latest screenshot"), isOn: $state.copyLastHotKeyOn)
                    if let error = state.copyHotKeyError { problemText(error) }
                    Toggle(tr("Показывать полочку, если встряхнуть файл", "Shake a dragged file to show the shelf"), isOn: $state.shakeToShow)
                }

                Section {
                    Toggle(tr("Прятать полочку на скринах и записях", "Hide the shelf in screenshots and recordings"), isOn: $state.hideFromCapture)
                } header: {
                    Text(tr("Приватность", "Privacy"))
                } footer: {
                    Text(tr("Некоторые программы записи всё равно могут её видеть.", "Some recording apps may still capture it."))
                }
            case .folder:
                Section {
                    LabeledContent(tr("Папка", "Folder")) {
                        Text(state.watchedFolder.path)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                            .help(state.watchedFolder.path)
                    }
                    if let problem = state.folderProblem {
                        HStack {
                            Label(problem.title.text, systemImage: "exclamationmark.triangle.fill")
                                .foregroundStyle(.orange)
                            Spacer()
                            Button(tr("Исправить…", "Fix…")) { state.showFolderHelp() }
                        }
                    }
                    HStack {
                        Button(tr("Выбрать папку…", "Choose Folder…")) { state.chooseFolder() }
                        if state.watchedFolder.standardizedFileURL != ScreencaptureSettings.suggestedFolder.standardizedFileURL {
                            Button(tr("Папка в «Изображениях»", "Use Pictures/Screenshots")) {
                                state.useFolder(ScreencaptureSettings.suggestedFolder)
                            }
                        }
                    }
                } footer: {
                    Text(tr("Это настройка самой macOS: сюда сохраняются все новые скрины и записи. Старые останутся на месте.", "This is the macOS setting: all new screenshots and recordings are saved here. Existing ones stay where they are."))
                }

                Section {
                    Picker(tr("Убирать старые в архив", "Archive old screenshots"), selection: $state.archiveAfterDays) {
                        Text(tr("Никогда", "Never")).tag(0)
                        Text(tr("Через 3 дня", "After 3 Days")).tag(3)
                        Text(tr("Через неделю", "After 1 Week")).tag(7)
                        Text(tr("Через 2 недели", "After 2 Weeks")).tag(14)
                        Text(tr("Через месяц", "After 1 Month")).tag(30)
                    }
                    LabeledContent(tr("Скринов названо", "Screenshots named"), value: state.namedCount.formatted())
                } footer: {
                    Text(tr(
                        "Незакреплённые скрины переезжают в папку «\(state.archiveFolder.lastPathComponent)». Ничего не удаляется.",
                        "Screenshots that aren’t pinned move to the “\(state.archiveFolder.lastPathComponent)” folder. Nothing is deleted."
                    ))
                }

                if !state.lostOriginals.isEmpty {
                    Section {
                        LabeledContent(tr("Оригиналы без скрина: \(state.lostOriginals.count)",
                                          "Originals without a screenshot: \(state.lostOriginals.count)")) {
                            Button(tr("Удалить…", "Delete…")) { state.deleteLostOriginals() }
                        }
                    } footer: {
                        Text(tr(
                            "Скрины до правок и размытия. Сами скрины ScreenShelf не нашёл: их удалили мимо Корзины или перенесли.",
                            "Screenshots as they were before edits and blur. ScreenShelf can’t find the screenshots themselves: they were moved or deleted without the Trash."
                        ))
                    }
                }
            case .updates:
                Section {
                    LabeledContent(tr("Версия", "Version"), value: state.currentVersion)
                    UpdateStatusRow()
                    Toggle(tr("Проверять обновления раз в день", "Check for updates daily"), isOn: $state.checkUpdates)
                } footer: {
                    if state.isDeveloperBuild {
                        Text(tr("Сборка разработчика: пересобирается в меню «Разработка».", "Developer build. Rebuild it from the Developer menu."))
                    }
                }
            case .feedback:
                Section {
                    Picker(tr("Тема", "Topic"), selection: $state.feedbackKind) {
                        ForEach(Feedback.Kind.allCases) { kind in
                            Text(kind.title.text).tag(kind)
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()

                    TextField(state.feedbackKind.prompt.text, text: $state.feedbackText,
                              prompt: Text(state.feedbackKind.prompt.text), axis: .vertical)
                        .labelsHidden()
                        .textFieldStyle(.plain)
                        .multilineTextAlignment(.leading)
                        .lineLimit(7, reservesSpace: true)
                        .padding(.vertical, 4)
                        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidUndoChange), perform: readUndoneText)
                        .onReceive(NotificationCenter.default.publisher(for: .NSUndoManagerDidRedoChange), perform: readUndoneText)
                    HStack {
                        Spacer()
                        let length = state.feedback.length, excess = state.feedback.excess
                        Group {
                            if excess > 0 { Text(tr("Лишних: \(excess)", "Too long by \(excess)")) }
                            Text(verbatim: "\(length)/\(Feedback.maxLength)")
                                .accessibilityLabel(tr("Символов: \(length) из \(Feedback.maxLength)",
                                                       "\(length) of \(Feedback.maxLength) characters"))
                        }
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(excess > 0 ? Color.red : Color.secondary)
                    }
                } footer: {
                    Text(tr(
                        "Откроется Telegram с готовым текстом, останется нажать «Отправить». К нему добавятся только версии ScreenShelf и macOS.",
                        "Telegram opens with your text filled in, so you only need to press Send. Only the ScreenShelf and macOS versions are added."
                    ))
                }
                Section {
                    HStack {
                        Button(tr("Написать на GitHub", "Post on GitHub")) { state.sendFeedbackToGitHub() }
                            .help(tr("Нужен аккаунт GitHub. Сообщение увидят все.", "Needs a GitHub account. Everyone can see the post."))
                        Spacer()
                        Button(tr("Отправить в Telegram", "Send in Telegram")) { state.sendFeedbackToTelegram() }
                            .buttonStyle(.borderedProminent)
                    }
                    .disabled(!state.feedback.canSend)
                    if let error = state.feedbackError { problemText(error) }
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 520)
        .onAppear { if tab == .folder { state.checkOriginals() } }
    }

    private func problemText(_ error: Phrase) -> some View {
        Text(error.text).font(.caption).foregroundStyle(.red)
    }
}

private struct TintSwatch: View {
    let tint: ShelfTint
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(tint.color ?? Color.gray.opacity(0.25))
                    .frame(width: 24, height: 24)
                if tint == .none {
                    Image(systemName: "circle.slash")
                        .font(.system(size: 12))
                        .foregroundStyle(.secondary)
                }
                Circle()
                    .strokeBorder(Color.primary.opacity(selected ? 0.8 : 0), lineWidth: 2)
                    .frame(width: 30, height: 30)
            }
            .frame(width: 32, height: 32)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(tint.title)
        .accessibilityLabel(tint.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}


/// Rainbow circle that opens the color wheel. A custom color shows in its center.
private struct CustomColorButton: View {
    let color: Color
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ZStack {
                Circle()
                    .fill(AngularGradient(
                        colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink, .red],
                        center: .center
                    ))
                    .frame(width: 24, height: 24)
                if selected {
                    Circle()
                        .fill(color)
                        .frame(width: 12, height: 12)
                        .overlay(Circle().stroke(Color.white, lineWidth: 1.5))
                } else {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .heavy))
                        .foregroundStyle(.white)
                        .shadow(radius: 1)
                }
                Circle()
                    .strokeBorder(Color.primary.opacity(selected ? 0.8 : 0), lineWidth: 2)
                    .frame(width: 30, height: 30)
            }
            .frame(width: 32, height: 32)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(tr("Свой цвет — любой оттенок из цветового колеса", "Custom color — pick any shade from the color wheel"))
        .accessibilityLabel(tr("Свой цвет", "Custom color"))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

/// What is known about updates, and the one thing to do about it.
private struct UpdateStatusRow: View {
    @Environment(AppState.self) private var state

    var body: some View {
        let status = state.updateStatus()
        LabeledContent {
            switch status {
            case let .available(version):
                Button(tr("Обновить до \(version)", "Update to \(version)")) {
                    state.isDeveloperBuild ? Developer.shared.rebuild() : state.showUpdateWindow()
                }
                .buttonStyle(.borderedProminent)
            case .checking, .installing:
                ProgressView().controlSize(.small)
            case .latest, .unknown:
                Button(tr("Проверить сейчас", "Check Now")) { check() }
            case .failed:
                Button(tr("Проверить ещё раз", "Check Again")) { check() }
            }
        } label: {
            if case let .available(version) = status {
                Text(tr("Вышла версия \(version)", "Version \(version) is available"))
            } else {
                Text(status.text(version: state.currentVersion).text)
            }
            if let error = state.updateInstallError { Text(error.text) }
        }
    }

    private func check() { Task { await state.checkForUpdates(manual: true) } }
}
