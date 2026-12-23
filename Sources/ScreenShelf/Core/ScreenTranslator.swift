import Foundation
import NaturalLanguage
import Translation

/// Translates screenshot text with Apple's system translator, right on the Mac.
/// Any text → the interface language, or the other language if it already matches.
/// Works with languages already downloaded in macOS (Settings → General → Language & Region → Translation Languages).
enum ScreenTranslator {
    enum Failure: PhraseError {
        case empty
        case languagesMissing

        var phrase: Phrase {
            switch self {
            case .empty:
                return Phrase("Текста на скрине не нашлось", "No text found in this screenshot")
            case .languagesMissing:
                return Phrase(
                    "Скачай языки для перевода: Системные настройки → Основные → Язык и регион → Языки перевода",
                    "Download the languages first: System Settings → General → Language & Region → Translation Languages"
                )
            }
        }
    }

    struct Result {
        let text: String
        let sourceName: String
        let targetName: String
    }

    /// Which language to translate from and to (language codes).
    static func direction(detected: String, language: AppLanguage) -> (source: String, target: String) {
        let own = language.rawValue
        guard detected.hasPrefix(own) else { return (detected, own) }
        return (own, language.other.rawValue)
    }

    static func translate(_ text: String, language: AppLanguage) async throws -> Result {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw Failure.empty }

        let detected = NLLanguageRecognizer.dominantLanguage(for: trimmed)?.rawValue ?? "en"
        let (sourceCode, targetCode) = direction(detected: detected, language: language)
        let source = Locale.Language(identifier: sourceCode)
        let target = Locale.Language(identifier: targetCode)

        let status = await LanguageAvailability().status(from: source, to: target)
        guard status == .installed else { throw Failure.languagesMissing }

        let session = TranslationSession(installedSource: source, target: target)
        let response = try await session.translate(trimmed)
        let names = Locale(identifier: language.rawValue)
        return Result(
            text: response.targetText,
            sourceName: names.localizedString(forLanguageCode: sourceCode) ?? sourceCode,
            targetName: names.localizedString(forLanguageCode: targetCode) ?? targetCode
        )
    }
}
