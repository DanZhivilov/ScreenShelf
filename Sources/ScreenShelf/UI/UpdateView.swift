import AppKit
import SwiftUI

/// The "ScreenShelf X is available" window: release notes and three buttons.
struct UpdateView: View {
    @Environment(AppState.self) private var state

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable()
                    .frame(width: 64, height: 64)
                VStack(alignment: .leading, spacing: 4) {
                    Text(tr("Доступна ScreenShelf \(state.availableUpdate?.version ?? "")",
                            "ScreenShelf \(state.availableUpdate?.version ?? "") Is Available"))
                        .font(.system(size: 18, weight: .bold))
                    Text(tr("У тебя версия \(state.currentVersion). Настройки и скрины сохранятся.",
                            "You have version \(state.currentVersion). Settings and screenshots are kept."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            VStack(alignment: .leading, spacing: 8) {
                Text(tr("Что нового", "What’s New"))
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
                Label(error.text, systemImage: "exclamationmark.triangle.fill")
                    .font(.callout)
                    .foregroundStyle(.red)
            }

            HStack(spacing: 10) {
                if state.installingUpdate {
                    ProgressView()
                        .controlSize(.small)
                    Text(tr("Скачиваю и устанавливаю… ScreenShelf сам перезапустится.", "Downloading and installing… ScreenShelf will reopen by itself."))
                        .foregroundStyle(.secondary)
                    Spacer()
                } else {
                    Button(tr("Пропустить", "Skip This Version")) { state.skipUpdate() }
                    Spacer()
                    Button(tr("Напомнить позже", "Remind Me Later")) { state.remindLater() }
                        .keyboardShortcut(.cancelAction)
                    Button(state.updateInstallError == nil ? tr("Установить", "Install") : tr("Попробовать снова", "Try Again")) {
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

    /// Release text from GitHub (supports **bold**, links and line breaks).
    private var notes: AttributedString {
        let raw = (state.availableUpdate?.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let text = raw.isEmpty ? tr("Исправления и улучшения.", "Bug fixes and improvements.") : raw
        let options = AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        return (try? AttributedString(markdown: text, options: options)) ?? AttributedString(text)
    }
}
