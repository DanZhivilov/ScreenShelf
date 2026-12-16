import AppKit
import SwiftUI

/// Окно «Доступна ScreenShelf X»: что нового и три кнопки.
struct UpdateView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Доступна ScreenShelf \(state.availableUpdate?.version ?? "")")
                        .font(.system(size: 18, weight: .bold))
                    Text("У тебя версия \(state.currentVersion). Настройки и скрины сохранятся.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Что нового")
                    .font(.headline)
                ScrollView {
                    Text(notes)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .textSelection(.enabled)
                }
                .frame(height: 140)
                .padding(12)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            if let error = state.updateInstallError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            HStack(spacing: 10) {
                if state.installingUpdate {
                    ProgressView()
                        .controlSize(.small)
                    Text("Скачиваю и устанавливаю… ScreenShelf сам перезапустится.")
                        .foregroundStyle(.secondary)
                    Spacer()
                } else {
                    Button("Пропустить") { state.skipUpdate() }
                    Spacer()
                    Button("Напомнить позже") { state.remindLater() }
                        .keyboardShortcut(.cancelAction)
                    Button(state.updateInstallError == nil ? "Установить" : "Попробовать снова") {
                        state.installUpdate()
                    }
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut(.defaultAction)
                }
            }
            .controlSize(.large)
        }
        .padding(28)
        .frame(width: 460)
    }

    /// Текст релиза с GitHub (поддерживает **жирный**, ссылки и переносы строк).
    private var notes: AttributedString {
        let raw = (state.availableUpdate?.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let text = raw.isEmpty ? "Исправления и улучшения." : raw
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
