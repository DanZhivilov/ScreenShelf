import AppKit
import SwiftUI

struct SettingsView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        @Bindable var state = state

        Form {
            Section {
                LabeledContent("Папка скриншотов") {
                    Text(state.watchedFolder.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                }
                Button("Перечитать") { state.startWatching() }
            } footer: {
                Text("Папка меняется в самом macOS: ⌘⇧5 → Параметры → Сохранить в. После смены нажми «Перечитать».")
            }

            Section("Основное") {
                Toggle("Запускать при входе в систему", isOn: Binding(
                    get: { state.launchAtLogin },
                    set: { state.setLaunchAtLogin($0) }
                ))
                if let error = state.loginError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
                VStack(alignment: .leading) {
                    Text("Полочка скрывается через \(Int(state.autoHideSeconds)) с")
                    Slider(value: $state.autoHideSeconds, in: 5...60, step: 5)
                }
                Picker("Хоткей полочки", selection: $state.hotKeyPreset) {
                    ForEach(HotKeyPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                }
                if let error = state.hotKeyError {
                    Text(error).font(.caption).foregroundStyle(.red)
                }
            }
        }
        .formStyle(.grouped)
        .frame(width: 480, height: 360)
    }
}
