import AppKit
import SwiftUI

/// Welcome window on first launch: what this is and how to use it.
struct WelcomeView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(spacing: 20) {
            Image(nsImage: NSApp.applicationIconImage)
                .resizable()
                .frame(width: 88, height: 88)

            VStack(spacing: 6) {
                Text("ScreenShelf")
                    .font(.system(size: 26, weight: .bold))
                Text(tr("Порядок в скриншотах", "Tidy screenshots, automatically"))
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 14) {
                row("camera.viewfinder",
                    tr("Делай скрины как обычно", "Take screenshots as usual"),
                    tr("⌘⇧4 — область, ⌘⇧3 — весь экран, ⌘⇧5 — запись. Скрин сам получит понятное имя из текста на нём.", "⌘⇧4 for a selection, ⌘⇧3 for the whole screen, ⌘⇧5 to record. Each one is named after the text in it."))
                row("rectangle.stack",
                    tr("Полочка всплывёт в углу", "The shelf pops up in the corner"),
                    tr("Перетаскивай скрины в Telegram и куда угодно. Клик по имени — переименовать. Вызвать: \(state.hotKeyPreset.title).",
                       "Drag screenshots into Telegram or anywhere else. Click a name to rename it. Open the shelf with \(state.hotKeyPreset.title)."))
                row("lock.shield",
                    tr("Скрины не покидают Мак", "Screenshots never leave your Mac"),
                    tr("Текст распознаётся на месте. В интернет — только проверка обновлений. Номера карт, телефоны и почты в имена не попадают.", "Text is recognized on your Mac. ScreenShelf only goes online to check for updates. Card numbers, phones, and emails never end up in file names."))
                row("folder",
                    tr("macOS спросит доступ к папке", "macOS will ask for folder access"),
                    tr("Это папка, куда сохраняются скрины. Нажми «Разрешить».", "It’s the folder where your screenshots are saved. Click Allow."))
                Divider()
                folderRow
            }
            .padding(16)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            Toggle(tr("Запускать при входе в систему", "Open at login"), isOn: Binding(
                get: { state.launchAtLogin },
                set: { state.setLaunchAtLogin($0) }
            ))
            .toggleStyle(.switch)

            Button {
                state.finishWelcome()
            } label: {
                Text(tr("Начать", "Get Started"))
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.glassProminent)
            .buttonBorderShape(.capsule)
            .controlSize(.extraLarge)
            .keyboardShortcut(.defaultAction)
        }
        .padding(28)
        .frame(width: 440)
    }

    /// The current folder stays unless the user picks another one. Nothing changes until Get Started.
    private var folderRow: some View {
        HStack {
            Text(tr("Сохранять скрины в", "Save screenshots to"))
                .font(.system(size: 13, weight: .semibold))
            Spacer()
            Menu {
                Button(tr("Оставить «\(state.watchedFolder.lastPathComponent)»", "Keep “\(state.watchedFolder.lastPathComponent)”")) {
                    state.welcomeFolder = nil
                }
                Button(tr("Папка «Screenshots» в «Изображениях»", "“Screenshots” in Pictures")) {
                    state.welcomeFolder = ScreencaptureSettings.suggestedFolder
                }
                Button(tr("Выбрать папку…", "Choose Folder…")) {
                    if let folder = state.pickFolder() { state.welcomeFolder = folder }
                }
            } label: {
                Text((state.welcomeFolder ?? state.watchedFolder).lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(maxWidth: 190, alignment: .trailing)
            .help((state.welcomeFolder ?? state.watchedFolder).path)
        }
    }

    private func row(_ symbol: String, _ title: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 18))
                .foregroundStyle(.tint)
                .frame(width: 24)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 13, weight: .semibold))
                Text(text)
                    .font(.system(size: 12))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
