import AppKit
import SwiftUI

enum SettingsTab: String, CaseIterable {
    case shelf = "Полочка"
    case general = "Основное"
    case updates = "Обновления"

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
                        Text("Цвет")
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
                            Text("Прозрачность")
                            Spacer()
                            Text("\(Int((state.shelfTransparency * 100).rounded()))%")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: $state.shelfTransparency, in: 0...1) {
                            Text("Прозрачность")
                        } minimumValueLabel: {
                            Image(systemName: "square.fill").foregroundStyle(.secondary)
                        } maximumValueLabel: {
                            Image(systemName: "square.dashed").foregroundStyle(.secondary)
                        }
                        .labelsHidden()
                    }

                    VStack(alignment: .leading) {
                        HStack {
                            Text("Прятать через")
                            Spacer()
                            Text("\(Int(state.autoHideSeconds)) с")
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Slider(value: Binding(
                                get: { state.autoHideSeconds },
                                set: { state.autoHideSeconds = $0.rounded() }
                            ), in: 1...60) { Text("Прятать через") }
                            .labelsHidden()
                            .accessibilityValue("\(Int(state.autoHideSeconds)) секунд")
                    }

                    Toggle("Точка на значке, когда есть новые скрины", isOn: $state.showNewDot)
                    Toggle("Показывать категорию на карточках", isOn: $state.showCategoryBadge)

                    Button("Стандартный размер полочки") { state.resetShelfSize() }
                } footer: {
                    Text("Пока открыты настройки, полочка видна и не прячется — сразу видно, что меняется.")
                }
            case .general:
                Section {
                    Toggle("Всплывать после скрина", isOn: Binding(
                        get: { !state.pausePopup },
                        set: { state.pausePopup = !$0 }
                    ))
                    Toggle("Не всплывать поверх видео и презентаций на весь экран", isOn: $state.quietInFullScreen)
                    Toggle("Встряхни мышку, перетаскивая файл, — появится полочка", isOn: $state.shakeToShow)
                    Toggle("Сразу копировать новый скрин в буфер", isOn: $state.autoCopyNew)
                    Picker("Убирать старые скрины в архив", selection: $state.archiveAfterDays) {
                        Text("Никогда").tag(0)
                        Text("Через 3 дня").tag(3)
                        Text("Через неделю").tag(7)
                        Text("Через 2 недели").tag(14)
                        Text("Через месяц").tag(30)
                    }
                    if state.archiveAfterDays > 0 {
                        Text("Незакреплённые скрины старше срока переезжают в папку «Архив ScreenShelf». Ничего не удаляется.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    VStack(alignment: .leading, spacing: 2) {
                        Toggle("Прятать полочку на скриншотах и записи экрана", isOn: $state.hideFromCapture)
                        Text("Полочка не попадёт в кадр. Экспериментально: часть программ записи может её всё равно видеть.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Toggle("Запускать при входе в систему", isOn: Binding(
                        get: { state.launchAtLogin },
                        set: { state.setLaunchAtLogin($0) }
                    ))
                    if let error = state.loginError {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                    Picker("Хоткей полочки", selection: $state.hotKeyPreset) {
                        ForEach(HotKeyPreset.allCases) { preset in
                            Text(preset.title).tag(preset)
                        }
                    }
                    if let error = state.hotKeyError {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                    Toggle("⌥⇧C — скопировать последний скрин", isOn: $state.copyLastHotKeyOn)
                    if let error = state.copyHotKeyError {
                        Text(error).font(.caption).foregroundStyle(.red)
                    }
                }

                Section {
                    LabeledContent("Папка скриншотов") {
                        Text(state.watchedFolder.path)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(.secondary)
                    }
                } footer: {
                    Text("Меняется в самом macOS: ⌘⇧5 → Параметры → Сохранить в.")
                }
            case .updates:
                Section {
                    LabeledContent("Версия", value: state.currentVersion)
                    if state.isDeveloperBuild {
                        Text("Сборка разработчика — обновляется кнопкой в меню «Разработка».")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Toggle("Проверять обновления раз в день", isOn: $state.checkUpdates)
                        HStack {
                            Button("Проверить сейчас") {
                                Task { await state.checkForUpdates(manual: true) }
                            }
                            if let update = state.availableUpdate {
                                Button("Установить \(update.version)…") { state.showUpdateWindow() }
                            }
                            if let status = state.updateStatus {
                                Text(status).font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                Section("Статистика") {
                    LabeledContent("Скринов разобрано", value: "\(state.namedCount)")
                    LabeledContent("Сэкономлено", value: "≈ \(state.savedMinutes) мин")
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


/// Радужный кружок: открывает цветовое колесо. Если выбран свой цвет — он в центре.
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
        .help("Свой цвет — любой оттенок из цветового колеса")
        .accessibilityLabel("Свой цвет")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}
