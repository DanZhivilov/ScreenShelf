import AppKit
import SwiftUI

/// Приветствие при первом запуске: что это и как пользоваться.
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
                Text("Порядок в скриншотах")
                    .foregroundStyle(.secondary)
            }

            VStack(alignment: .leading, spacing: 14) {
                row("camera.viewfinder",
                    "Делай скрины как обычно",
                    "⌘⇧4 — область, ⌘⇧3 — весь экран, ⌘⇧5 — запись. Скрин сам получит понятное имя из текста на нём.")
                row("rectangle.stack",
                    "Полочка всплывёт в углу",
                    "Перетаскивай скрины в Telegram и куда угодно. Клик по имени — переименовать. Вызвать: \(state.hotKeyPreset.title).")
                row("lock.shield",
                    "Скрины не покидают Мак",
                    "Текст распознаётся на месте. В интернет — только проверка обновлений. Номера карт, телефоны и почты в имена не попадают.")
                row("folder",
                    "macOS спросит доступ к папке",
                    "Это папка, куда сохраняются скрины. Нажми «Разрешить».")
            }
            .padding(16)
            .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

            Toggle("Запускать при входе в систему", isOn: Binding(
                get: { state.launchAtLogin },
                set: { state.setLaunchAtLogin($0) }
            ))
            .toggleStyle(.switch)

            Button {
                state.finishWelcome()
            } label: {
                Text("Начать")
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
