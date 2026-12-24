import AppKit
import SwiftUI

enum SettingsTab: CaseIterable {
    case shelf, general, updates

    var title: Phrase {
        switch self {
        case .shelf: Phrase("Полочка", "Shelf")
        case .general: Phrase("Основное", "General")
        case .updates: Phrase("Обновления", "Updates")
        }
    }

    var symbol: String {
        switch self {
        case .shelf: "rectangle.stack"
        case .general: "gearshape"
        case .updates: "arrow.down.circle"
        }
    }
}

struct SettingsView: View {
    let tab: SettingsTab
    @Environment(AppState.self) private var state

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

                Section {
                    Toggle(tr("Всплывать после скрина", "Show the shelf after each screenshot"), isOn: Binding(
                        get: { !state.pausePopup },
                        set: { state.pausePopup = !$0 }
                    ))
                    Toggle(tr("Не всплывать поверх видео и презентаций на весь экран", "Stay hidden over full-screen videos and presentations"), isOn: $state.quietInFullScreen)
                    Toggle(tr("Встряхни мышку, перетаскивая файл, — появится полочка", "Shake the pointer while dragging a file to show the shelf"), isOn: $state.shakeToShow)
                    Toggle(tr("Сразу копировать новый скрин в буфер", "Copy new screenshots to the clipboard"), isOn: $state.autoCopyNew)
                    Picker(tr("Убирать старые скрины в архив", "Archive old screenshots"), selection: $state.archiveAfterDays) {
                        Text(tr("Никогда", "Never")).tag(0)
                        Text(tr("Через 3 дня", "After 3 Days")).tag(3)
                        Text(tr("Через неделю", "After 1 Week")).tag(7)
                        Text(tr("Через 2 недели", "After 2 Weeks")).tag(14)
                        Text(tr("Через месяц", "After 1 Month")).tag(30)
                    }
                    if state.archiveAfterDays > 0 {
                        Text(tr(
                            "Незакреплённые скрины старше срока переезжают в папку «\(state.archiveFolder.lastPathComponent)». Ничего не удаляется.",
                            "Older screenshots that aren’t pinned move to the “\(state.archiveFolder.lastPathComponent)” folder. Nothing is ever deleted."
                        ))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Toggle(tr("Прятать полочку на скриншотах и записи экрана", "Hide the shelf in screenshots and recordings"), isOn: $state.hideFromCapture)
                        Text(tr("Полочка не попадёт в кадр. Экспериментально: часть программ записи может её всё равно видеть.", "Keeps the shelf out of the frame. Experimental: some recording apps may still capture it."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Toggle(tr("Запускать при входе в систему", "Open at login"), isOn: Binding(
                        get: { state.launchAtLogin },
                        set: { state.setLaunchAtLogin($0) }
                    ))
                    if let error = state.loginError {
                        Text(error.text).font(.caption).foregroundStyle(.red)
                    }
                    Picker(tr("Хоткей полочки", "Shelf shortcut"), selection: $state.hotKeyPreset) {
                        ForEach(HotKeyPreset.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }
                    if let error = state.hotKeyError {
                        Text(error.text).font(.caption).foregroundStyle(.red)
                    }
                    Toggle(tr("⌥⇧C — скопировать последний скрин", "⌥⇧C copies the latest screenshot"), isOn: $state.copyLastHotKeyOn)
                    if let error = state.copyHotKeyError {
                        Text(error.text).font(.caption).foregroundStyle(.red)
                    }
                }

                Section {
                    LabeledContent(tr("Папка скриншотов", "Screenshots folder")) {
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
            case .updates:
                Section {
                    LabeledContent(tr("Версия", "Version"), value: state.currentVersion)
                    if state.isDeveloperBuild {
                        Text(tr("Сборка разработчика — обновляется кнопкой в меню «Разработка».", "Developer build. Update it from the “Разработка” menu."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Toggle(tr("Проверять обновления раз в день", "Check for updates daily"), isOn: $state.checkUpdates)
                        HStack {
                            Button(tr("Проверить сейчас", "Check Now")) {
                                Task { await state.checkForUpdates(manual: true) }
                            }
                            if let update = state.availableUpdate {
                                Button(tr("Установить \(update.version)…", "Install \(update.version)…")) { state.showUpdateWindow() }
                            }
                            if let status = state.updateStatus {
                                Text(status.text).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section(tr("Статистика", "Statistics")) {
                    LabeledContent(tr("Скринов разобрано", "Screenshots organized"), value: "\(state.namedCount)")
                    LabeledContent(tr("Сэкономлено", "Time saved"), value: tr("≈ \(state.savedMinutes) мин", "≈ \(state.savedMinutes) min"))
                }
            }
        }
        .formStyle(.grouped)
        .scrollDisabled(true)
        .fixedSize(horizontal: false, vertical: true)
        .frame(width: 520)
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
